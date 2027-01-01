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

## Confirmed Root Causes (2026-12-31, `streaming` & `registry`)

1. **Stale `:5000` registry URLs still running live on `streaming` (`co-axm1-media`):**
   - `navidrome`, `immich_server`, and `immich_machine_learning` were still running with `registry.baremetalcloud.org:5000/...` even though `streaming.yml` in Git already uses canonical `:443`.
   - Every nightly `podman-auto-update.service` run failed with `dial tcp 10.0.5.10:5000: connect: connection refused`.
2. **Tag + `@sha256:` digest combined with `AutoUpdate=registry`:**
   - `immich_postgres` and `redis` (`valkey:9`) in `streaming.yml` pin both tag and `@sha256:` digest while inheriting `default_auto_update_strategy: 'registry'`.
   - Podman rejects these with `Docker references with both a tag and digest are currently not supported`, forcing `podman-auto-update.service` to exit `125` every morning even once `:5000` is fixed.
3. **Verification blind spot in `roles/podman/tasks/verify.yml` and `roles/quadlet_service/tasks/verify.yml`:**
   - `roles/podman/tasks/verify.yml` only checked `podman-auto-update.timer` (`enabled` + `active`), never `loginctl` linger or `podman auto-update --dry-run`.
   - `roles/quadlet_service/tasks/verify.yml` only checked `'AutoUpdate=' in unit_file`, never forbidding `AutoUpdate=registry` on `@sha256:` pins. (Port/connectivity reachability is tested behaviorally by `podman auto-update --dry-run`, not hardcoded legacy port checks.)

*(Zot logs on `registry` confirmed `onDemand: true` IS actively refreshing repositories when actually reached on `:443`.)*

## Diagnostic Plan (Read-Only, Minimal Containers — No `jq`)

1. On `co-axm1-media` (`streaming`): inspect `navidrome` running digest/labels, `podman-auto-update.timer`, `podman-auto-update.service` status & journal, `loginctl show-user bmc`, and `podman auto-update --dry-run`.
2. On `co-axm1-reg` (`registry`): inspect Zot logs for `navidrome` and `thanos` sync attempts/errors, and compare the manifest digest served by Zot vs. upstream Docker Hub.
3. On one Hetzner container (e.g. `de-fsn1-remote` / `remote`): confirm whether `podman-auto-update.service` succeeded or failed cross-site too.
