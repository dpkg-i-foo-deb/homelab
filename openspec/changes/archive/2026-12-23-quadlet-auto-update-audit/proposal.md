# Proposal: Audit & Enforce Automatic Quadlet Upgrades Across the Homelab

## Why

Timely image upgrades are the homelab's primary CVE-patching mechanism, yet **Termix on `de-fsn1-remote` (`remote`) has not picked up a published upstream release**. Every Quadlet sets `AutoUpdate=registry`, which creates the false impression that the whole fleet self-updates. Nothing in the repository proves that upgrades actually happen, so any service could be silently running months-old, vulnerable images.

## Observed Codebase Findings (Read-Only Inspection)

1. **`podman-auto-update.timer` is never enabled by Ansible.**
   - `roles/quadlet_service/tasks/quadlet.yml` adds `AutoUpdate={{ default_auto_update_strategy }}` (`registry`) and `Pull=newer`, but `rg "podman-auto-update" ansible/ infra/` returns **zero** matches.
   - `AutoUpdate=` is only a label; for rootless Quadlets the **user** timer (`systemctl --user enable --now podman-auto-update.timer` as `bmc`) must be enabled. Debian ships it disabled. Unless enabled manually per container, **no automatic upgrade ever runs**.
2. **Registry auth was broken fleet-wide until `34c7698`.** `homelab_registry_user` (`bmc`) was missing from Zot's `htpass` (`pull`/`builder` only), so any `podman auto-update` run that did exist would have failed with `401` against `registry.baremetalcloud.org`.
3. **Ansible deploys never force-refresh images.** `roles/quadlet_service/tasks/image.yml` calls `containers.podman.podman_image` without `force: true` (commented out), so re-running playbooks does not pull a newer `:latest` once a local copy exists. `Pull=newer` only acts when the unit (re)starts.
4. **Zot on-demand cache freshness is unverified.** Upstream mirrors (`/dockerhub`, `/quay`, `/ghcr`, `/lscr`) use `onDemand: true` without `pollInterval`. Zot ≥ v2.1.22 re-checks upstream for already-cached tags only after a manifest check interval; how long `latest` can stay stale on `co-axm1-reg` / `de-fsn1-reg` is unknown and must be measured.
5. **Inconsistent image sources and tag policies (`ansible/playbooks/*.yml`):**
   - Direct Docker Hub pulls bypassing Zot (violating the Docker Hub last-resort rule): `docker.io/headscale/headscale:stable` (`vpn.yml`), `docker.io/vaultwarden/server:latest` and `docker.io/library/postgres:latest` (`security.yml`), `docker.io/spx01/blocky:latest` (`dns.yml`), `docker.io/grafana/promtail:latest` (`reverse_proxy.yml`).
   - Direct upstream pulls: `quay.io/keycloak/keycloak:latest`, `ghcr.io/twin/gatus:stable`, `ghcr.io/project-zot/zot:latest` (intentional public bootstrap).
   - **`postgres:latest` with `AutoUpdate=registry` is dangerous** — an automatic major-version jump breaks the on-disk data format for Keycloak's database.
   - `quay/oauth2-proxy/oauth2-proxy` (`knowledge.yml`, `code.yml`) has no explicit tag.
   - `localhost/caddy-custom:latest` (`reverse_proxy.yml`) and the homelab-built `caddy-bmc`, `code-server-bmc`, `ansible-woodpecker` depend on `build_images.yml` rebuilds (no scheduled rebuild for upstream base-image CVEs).
6. **No verification or observability.** No `tasks/verify.yml` asserts the timer is active, no audit script reports image age/digest drift, and failed auto-updates (with Podman's automatic rollback) are invisible.

## What Changes

1. **Read-only investigation first (Termix on `remote` as the canary):** determine exactly why Termix did not upgrade (timer state, `podman auto-update --dry-run`, local vs Zot vs upstream digests, Zot sync logs).
2. **Fleet-wide audit helper** `scripts/audit_podman_auto_update.sh` (zero secrets, reusable) reporting per container: timer enabled/next run, last `podman-auto-update` result, every Quadlet's `AutoUpdate=` label, image reference, local digest vs registry digest, and image age.
3. **Role-owned enforcement in `roles/quadlet_service/`** (or `roles/podman/` for the per-user timer): declaratively enable `podman-auto-update.timer` for `container_user` with a staggered, randomized schedule (away from `:00`), and add `tasks/verify.yml` assertions (timer enabled + active, every deployed Quadlet carries `AutoUpdate=`).
4. **Zot freshness guarantees:** confirm and configure Zot's upstream manifest re-check behavior on both registries so cached mutable tags (`latest`, `stable`, `release`, `v3`) refresh within a bounded window that precedes the auto-update timer.
5. **Image source & tag-policy cleanup:** route all eligible images through Zot (`/dockerhub`, `/quay`, `/ghcr`), keep only public bootstrap exceptions (Zot, Caddy bootstrap), pin stateful databases to a **major** tag (e.g., `postgres:17`), and give every image an explicit tag.
6. **Homelab-built images:** schedule periodic rebuilds of `caddy-bmc`, `code-server-bmc`, and `ansible-woodpecker` (Woodpecker cron) so base-image CVEs are picked up, and let `AutoUpdate=registry` roll them out.
7. **Documentation:** update `README.md` (CI/CD + workloads diagrams/tables) and `openspec/ROADMAP.md`.

## Out of Scope

- Full Quadlet overhaul (`.image`/`.volume` units, restart semantics, `0777` bind-mount defaults) — separate ROADMAP task.
- Release notification tooling (DIUN/Renovate) and FOSS vulnerability scanning — separate ROADMAP tasks (this change only makes updates *happen*).
- Immich systemd dependency refactor — separate ROADMAP task (only its tag policy is audited here).
- Hypervisor package upgrades (`unattended-upgrades`) — containers only.

## Impact

- **Ansible:** `roles/quadlet_service/` (and/or `roles/podman/`), `ansible/playbooks/{security,vpn,dns,reverse_proxy,monitoring,knowledge,code,streaming}.yml`, `ansible/playbooks/templates/zot/config.json.j2`.
- **CI:** new/updated `.woodpecker/build-images.yaml` cron.
- **Scripts:** new `scripts/audit_podman_auto_update.sh`.
- **Risk:** automatic restarts of services during the update window; mitigated by staggered timers, Podman's built-in rollback, and pinning stateful databases to major versions.
