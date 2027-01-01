# Design: Audit & Fix Fleet-Wide Podman Auto-Update and Zot Upstream Sync

## Observed Codebase Flaws (Pre-Diagnostic Audit)

1. **Zot `config.json.j2` — no `pollInterval` on upstream pull-through caches:**
   - All 4 upstream registries (`index.docker.io`, `quay.io`, `ghcr.io`, `lscr.io`) declare `"onDemand": true` with **no `pollInterval`**.
   - `storage.retention` keeps tags `pulledWithin: "720h"` and `pushedWithin: "720h"` (30 days).
   - Risk: mutable tags (`:latest`, `:stable`) may remain pinned to an older digest in Zot's cache for weeks, causing `podman auto-update` to see "no change" even when upstream released security fixes (`deluan/navidrome:latest` `v0.64.1` → `v0.66.0`).
2. **`roles/podman/tasks/verify.yml` — blind to failed `podman-auto-update.service` runs:**
   - Checks `podman-auto-update.timer` (`UnitFileState == 'enabled'`, `ActiveState == 'active'`) and `auth.json` + `/v2/` HTTP 200.
   - Does **not** check `loginctl show-user <user> -p Linger`, does **not** check `podman-auto-update.service` `Result`/`ExecMainStatus`, and does **not** test `podman auto-update --dry-run`.
3. **`roles/quadlet_service/tasks/verify.yml` — weak string check:**
   - Only asserts `'AutoUpdate=' in unit_file` rather than verifying Podman recognizes the container under `AutoUpdate=registry` (`io.containers.autoupdate=registry` label on the running container).
4. **Possible Zot `onDemand` / upstream auth / rate-limit failure:**
   - `quay/thanos/thanos:latest` failed with `repository name not known to registry` during the paused observability change — live Zot logs will confirm whether upstream `sync` is failing silently or returning stale/missing manifests.

## Root Cause Hypotheses (To Confirm Live)

- **H1 (Zot stale cache):** `co-axm1-media`'s `podman-auto-update.service` ran cleanly, queried Zot, and Zot returned the cached `0.64.1` digest instead of refreshing from Docker Hub.
- **H2 (Auto-update service failing silently):** `podman-auto-update.timer` fired, but `podman-auto-update.service` failed (auth, network, DNS, `XDG_RUNTIME_DIR`, or disk space).
- **H3 (Linger missing or timer never ran):** User systemd instance stops when SSH disconnects, so the `04:00` timer never executes.
- **H4 (Label / image mismatch on running container):** Running `navidrome` container lacks `io.containers.autoupdate=registry` or still points at an old image reference/digest.
- **H5 (Multiple of the above simultaneously).**

## Diagnostic Plan (Read-Only, Minimal Containers — No `jq`)

1. On `co-axm1-media` (`streaming`): inspect `navidrome` running digest/labels, `podman-auto-update.timer`, `podman-auto-update.service` status & journal, `loginctl show-user bmc`, and `podman auto-update --dry-run`.
2. On `co-axm1-reg` (`registry`): inspect Zot logs for `navidrome` and `thanos` sync attempts/errors, and compare the manifest digest served by Zot vs. upstream Docker Hub.
3. On one Hetzner container (e.g. `de-fsn1-remote` / `remote`): confirm whether `podman-auto-update.service` succeeded or failed cross-site too.
