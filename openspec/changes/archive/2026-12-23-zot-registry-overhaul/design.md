# Design

## Context (Verified Read-Only Audit)

- **Why `:5000` existed:** Legacy Linux bridge setup + Harbor/Zot proxy workaround split the API onto `co-axm1-proxy:5000` with `header_down Www-Authenticate` rewriting (`templates/caddy/sites/home-server/zot.caddy.j2:20-53`). Meanwhile, `co-axm1-proxy:443` (`lines 1-18`) **already** proxies all paths (including `/v2/*`, `/service/*`, `/c/*`) to `http://10.0.0.14:5000`, and `de-fsn1-proxy:443` proxies `registry.baremetalcloud.org` to `https://lan.registry.baremetalcloud.org` (no `:5000` at all!).
- **Split-horizon DNS already handles internal routing:**
  - `co-axm1-dns-lab` (`10.0.2.5`) resolves `registry.baremetalcloud.org` → `10.0.5.10` (`co-axm1-proxy`).
  - `co-axm1-dns-home` (`10.0.2.2`) & `co-axm1-dns-vpn` (`10.0.2.4`) resolve `registry.baremetalcloud.org` → `192.168.8.10` (which forwards `443`, **not** `5000`, to `10.0.5.10`).
  - Public DNS resolves `registry.baremetalcloud.org` → `46.224.174.85` (`de-fsn1-proxy:443`).
  - **Result:** Removing `:5000` and standardizing on bare `registry.baremetalcloud.org` (`:443`) makes **every** client (on-prem containers, cloud containers, Woodpecker CI, home LAN, VPN) use the exact same URL and auth key!
- **Current `:5000` caller inventory (10 files + 9 Woodpecker pipelines):**
  - `ansible/inventory/production/group_vars/site_co_axm1.yml`
  - `ansible/playbooks/{automation,build_images,code,reverse_proxy,streaming,torrent}.yml`
  - `ansible/playbooks/templates/code_server/Containerfile.j2`
  - `ansible/playbooks/templates/caddy/sites/home-server/zot.caddy.j2`
  - `.woodpecker/{base-config,build-images,deploy-code,deploy-dns,deploy-knowledge,deploy-monitoring,deploy-reverse-proxy,deploy-site,deploy-streaming}.yaml|yml`
- **Current `:443` explicit caller inventory (4 files):**
  - `ansible/inventory/production/group_vars/site_de_fsn1.yml`
  - `ansible/playbooks/{remote,knowledge,security}.yml`
- **Already bare `registry.baremetalcloud.org`:** `monitoring.yml`, `reverse_proxy.yml` (VPS play).
- **Security & hygiene findings in `registry.yml` / Zot:**
  - `mode: '0755'` on `/var/zot/config.json`, `/var/zot/htpass`, and `/var/zot/sync-creds.json`!
  - Hardcoded bcrypt hash (cost `05`) committed in `templates/zot/htpass.j2`.
  - Inline `!vault` DockerHub/Quay sync credentials inside `ansible/playbooks/registry.yml`.
  - `log.level: "debug"` in `templates/zot/config.json.j2`.
  - Stale `import logging harbor.log` in both `zot.caddy.j2` files.
  - `ghcr.io/project-zot/zot:latest` floating image tag.
  - Single shared credential across all 18 containers (no RBAC separation between read-only pull and push/admin).
  - No `tasks/verify.yml` assertions for Zot or Podman auth persistence.
- **Note on XDG paths:** Moving `/var/zot` → `~/.config/zot` is intentionally **deferred** to the dedicated XDG migration roadmap task so this change stays focused and easy to roll back.

## Decisions

### Decision 1: Canonical Registry Hostname (`registry.baremetalcloud.org`, zero port suffix)
- **Why bare hostname (not `:443`)?** Container tools (`podman`, `buildah`, `skopeo`) normalize default HTTPS ports inconsistently in `auth.json` keys (`registry.baremetalcloud.org` vs `registry.baremetalcloud.org:443`). Using the bare hostname everywhere guarantees a **single key** in `auth.json` works for every client (`co-axm1`, `de-fsn1`, Woodpecker CI, LAN, VPN).
- **Zero-downtime parallel transition:** Keep Caddy's `:5000` block intact while migrating all playbooks, `Containerfile.j2`, and `.woodpecker/*` files first. Remove the `:5000` block from `home-server/zot.caddy.j2` **only after** verifying zero traffic hits `:5000` and all Woodpecker pipelines succeed on `registry.baremetalcloud.org`.
- **Zot internal port:** Zot itself continues listening on `http://10.0.0.14:5000` inside `co-axm1-reg` — Caddy terminates TLS on `443`.

### Decision 2: Persistent Podman Credentials via `~/.config/containers/auth.json` (`0600`)
Per official `containers-auth.json(5)` documentation:
- On Linux, `podman login` writes to **`${XDG_RUNTIME_DIR}/containers/auth.json`** (`/run/user/$UID/containers/auth.json`), which lives on **tmpfs** and disappears on reboot/logout.
- On read, Podman automatically searches:
  1. `$REGISTRY_AUTH_FILE` (if set)
  2. `${XDG_RUNTIME_DIR}/containers/auth.json`
  3. **`${XDG_CONFIG_HOME}/containers/auth.json`** (`~/.config/containers/auth.json`) — **persistent, Podman-native!**
  4. `$HOME/.docker/config.json` (Docker fallback)
- **Proposed implementation in `roles/podman/` (owning role):**
  - Template `{{ podman_user_home }}/.config/containers/auth.json` (`owner/group` matching target user, **`mode: '0600'`**, `no_log: true`) containing the base64 `auth` entry for `registry.baremetalcloud.org` (and optional pull-only/builder credentials per host).
  - Do **not** rely on setting `REGISTRY_AUTH_FILE` globally inside `/etc/containers/containers.conf` unless Phase 0 proves Debian 13's Podman version fails fallback reads (we saw upstream issues with `containers.conf` `env = ["REGISTRY_AUTH_FILE=..."]` behaving inconsistently for some commands).
  - **Per-user matrix:**
    - `container_user` (`bmc`): `/home/bmc/.config/containers/auth.json` (`bmc:bmc`, `0600`) — **required on all workload containers**.
    - `root`: `/root/.config/containers/auth.json` (`root:root`, `0600`) — **optional flag** (`podman_install_root_auth: false` by default, enabled only on hosts where `root` runs Podman directly, or `true` if operator confirms wanting root pulls everywhere).
    - `ansible` user: Ansible tasks use `become: true` + `become_user: '{{ container_user }}'`, so they automatically read `bmc`'s `~/.config/containers/auth.json`. Only install on `ansible`'s home if an un-elevated Podman task exists (Phase 0 check).
  - **Phase 0 live gate:** Before removing `podman_login` tasks, verify on a single low-risk container (e.g., `co-axm1-dns-lab` or `co-axm1-mon`) running Debian 13's Podman:
    1. Delete `/run/user/$(id -u bmc)/containers/auth.json`.
    2. Confirm `podman login --get-login registry.baremetalcloud.org` and `podman pull registry.baremetalcloud.org/dockerhub/library/alpine:latest` (or a homelab image) succeed using `~/.config/containers/auth.json` alone.
    3. Confirm `podman auto-update --dry-run` also reads `~/.config/containers/auth.json` cleanly.

### Decision 3: Zot Config, Secret, RBAC & Retention Hardening (Non-Quadlet)
- **Permissions:** `htpass` and `sync-creds.json` → `0600` (`bmc:bmc`), `config.json` → `0640` (`bmc:bmc`).
- **Remove hardcoded hash:** Replace the literal bcrypt hash in `templates/zot/htpass.j2` with a vaulted credential/hash (rotate password, bcrypt cost `>= 10`/`12` — **never** commit plaintext or fast cost-`05` hashes).
- **Move inline `!vault` vars:** Move DockerHub & Quay sync credentials from `ansible/playbooks/registry.yml` into `ansible/inventory/production/host_vars/co-axm1-reg/vault.yml`.
- **RBAC (recommended):** Split into two Zot users via `http.accessControl`:
  - `pull` user (read-only across `**`) — distributed to all workload containers in `~/.config/containers/auth.json`.
  - `ci` / `builder` user (read + create + update) — used **only** by `build_images.yml` (`co-axm1-code` / `co-axm1-bastion`) and Woodpecker CI.
- **Retention policy audit:** Inspect `storage.retention` (`deleteUntagged: true`, `pulledWithin: 720h`, `pushedWithin: 720h`) against Zot's official docs to confirm whether unused **pinned** tags can be evicted after 30 days if a container doesn't re-pull frequently (consider pinning-safe policy or longer `pulledWithin` for custom images like `caddy-bmc`, `code-server-bmc`, `ansible-woodpecker`).
- **Logging:** Lower `log.level` from `"debug"` to `"info"` in `config.json.j2`; rename `harbor.log` → `zot.log` in both `zot.caddy.j2` templates.
- **Upstream `sync` & image pinning:** Verify GHCR/LSCR anonymous rate limits and decide whether to add credentials; document pinning `ghcr.io/project-zot/zot` to a minor version tag (e.g., `v2.x.y`) instead of floating `:latest`.

### Decision 4: Verification & Rollout Strategy (Zero-Downtime)
- Add `roles/podman/tasks/verify.yml` (`tags: [verify]`, `when: not ansible_check_mode`): checks `~/.config/containers/auth.json` exists (`0600`) and validates registry login via `podman login --get-login`.
- Add read-only Zot verification tasks (in a new owning role or `registry.yml` `post_tasks:` pending role refactor): validate `/var/zot/config.json` JSON syntax, check `0600`/`0640` permissions, probe `https://registry.baremetalcloud.org/v2/` with pull creds, and check `/blobs` free disk space.
- **Note on `latest`-tag auto-updates:** Do NOT implement Quadlet `.image`/timer changes here — document the chosen strategy (e.g., `podman auto-update` timer + `Label=io.containers.autoupdate=registry` vs Renovate/CI rebuild) as an input to the separate Quadlet overhaul task.
- **Note on HA (Architecture Constraint):** No Kubernetes. If registry HA is desired in the future, run a secondary read-through Zot mirror container on `de-fsn1` via Podman + Caddy across Incus servers.

## Confirmed Decisions & Research Findings (`2026-12-23`)

1. **RBAC split (approved):** Read-only `pull` user for all workload containers + `builder`/`ci` push+pull user for `build_images.yml`, `bastion`, and Woodpecker CI. Template support is added behind `registry_rbac_enabled: false` until the user generates and vaults the new credentials in `host_vars/co-axm1-reg/vault.yml` (preventing lockout).
2. **Zot image tag analysis (`ghcr.io/project-zot/zot`):** Verified directly on the GHCR package page — Zot publishes **only** `latest` (currently `v2.1.24`, `sha256:d8e10654...`), `nonroot` (`v2.1.24-nonroot`), and exact semver tags (`v2.1.24`, `v2.1.23`, `v2.1.22`, `v2.1.21`, ...). There is **no `:v2`, `:v2.1`, or `:release` floating tag**. Using **`ghcr.io/project-zot/zot:latest`** tracks the latest release automatically (`v2.1.24`, including CVE-2026-31801 fix in `v2.1.15+` and `htpasswd` hot-reload).
3. **Keycloak OIDC for Zot Web UI (approved; repo quotas skipped):**
   - Added `http.externalUrl`, `http.auth.apikey: true`, and `http.auth.openid.providers.oidc` (pointing to `https://auth.baremetalcloud.org/realms/{{ homelab_realm }}`) plus separate `/etc/zot/oidc-credentials.json` (`mode: '0600'`, `no_log: true`), gated behind `registry_oidc_enabled: false` until the vaulted `registry_oidc_client_secret` is added.
   - `ansible/playbooks/security.yml` registers the Zot Keycloak client automatically (`client_id`: `registry_oidc_client_id | default('zot')`, `redirect_uri`: `https://registry.baremetalcloud.org/zot/auth/callback/oidc`, `client-secret`) when `registry_oidc_enabled: true`.
   - **Startup behavior (project-zot/zot#4603):** If Keycloak is briefly unreachable at boot, Zot may exit on eager OIDC discovery; Quadlet's 5-second restart policy retries automatically until Keycloak is ready.
4. **Software release notifier:** Added to `openspec/ROADMAP.md`.
5. **Can Zot be distributed across AZs without Kubernetes? YES — two official modes:**
   - **Active/active or active/standby `sync` (recommended for this homelab):** Each AZ runs a standalone Zot Podman container with its own local `/blobs` storage behind its local Caddy, using Zot's built-in `sync` extension to mirror the peer instance periodically or on demand. Zero K8s, zero shared storage SPOF; small sync-poll lag window between pushes and mirror visibility.
   - **Scale-out clustering (`v2.1.0+`):** Stateless replicas with shared S3 + Redis/shared cache (works on bare metal without K8s, but introduces a shared S3 dependency). Tracked as a follow-up in `openspec/ROADMAP.md`.
6. **No Docker Hub / Docker Registry (last resort):** Recorded in `AGENTS.md` and `openspec/config.yaml`. Prefer Zot → `ghcr.io` / `quay.io` / other registries; Docker Hub is last resort.
7. **Chicken-and-egg bootstrap images:** Critical services like **Caddy** and **Zot** must be pullable from public registries without depending on private Zot auth (or Zot behind Caddy). Zot already pulls from `ghcr.io/project-zot/zot:latest`; publishing `caddy-bmc` publicly to `ghcr.io` is tracked as a follow-up in `openspec/ROADMAP.md`.
8. **Keep Caddy for all TLS:** Confirmed; standalone FOSS ACME DNS-01 evaluation stays in `openspec/ROADMAP.md`.
9. **Nuke `:5000` after testing `:443`:** All callers are unified on bare `registry.baremetalcloud.org` first while Caddy's `:5000` block remains active strictly until the operator verifies `:443` pulls/pushes live — then remove `:5000` in one clean follow-up commit.

## Risks & Mitigations

| Risk | Mitigation |
| --- | --- |
| Woodpecker CI fails to pull `ansible-woodpecker:latest` during `:5000` → `:443` cutover | Keep Caddy's `:5000` listener active until ALL 9 `.woodpecker/*` files are switched to `registry.baremetalcloud.org` and tested green. |
| Large image push hits Coraza WAF rule or body-size limit on `:443` | Test `build_images.yml` push over `443` in Phase 2 **before** removing `:5000`. |
| Debian 13 Podman ignores `~/.config/containers/auth.json` on some command | Phase 0 live test deletes `/run/user/$UID/containers/auth.json` and tests `pull`, `login --get-login`, and `auto-update --dry-run` before removing `podman_login`. |
| Zot retention deletes custom homelab images after 30 days | Check `storage.retention` dry-run logs & exclude custom top-level repos (`caddy-bmc`, `code-server-bmc`, `ansible-woodpecker`) from aggressive eviction. |
| Hardcoded bcrypt hash / password rotation locks out containers | Deploy new dual-entry `htpass` temporarily during rotation (old + new), roll out `auth.json` fleet-wide, verify, then remove old entry. |
