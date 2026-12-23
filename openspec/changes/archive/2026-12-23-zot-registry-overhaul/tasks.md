# Tasks

> **Safety reminder:** Plan only during `/openspec-propose`. Keep Caddy's `:5000` listener active until **every** container and Woodpecker CI pipeline is migrated and verified on `registry.baremetalcloud.org`. Do **not** touch Quadlet layout or `/var/zot` path (separate roadmap tasks). Do **not** print, decrypt, or commit plaintext secrets or vault values.

## 0. Pre-Flight Investigation & User Decisions

- [x] 0.1 Confirm the 5 open questions in `design.md` (RBAC `pull`/`builder` split approved, Zot `:v2` tag selected, non-K8s `sync` HA researched, Docker Hub last resort + public bootstrap images added to `AGENTS.md`, Caddy kept for all TLS).
- [x] 0.2 Verify Debian 13's Podman version on one low-risk container (e.g., `co-axm1-dns-lab` or `co-axm1-mon`) honors `~/.config/containers/auth.json` (`0600`) fallback when `/run/user/$(id -u bmc)/containers/auth.json` is absent:
  - Test `podman login --get-login registry.baremetalcloud.org` *(returned `bmc` on `dns-homelab`)*.
  - Test `podman pull` of a homelab image *(verified streaming layers from `registry.baremetalcloud.org/ansible-woodpecker:latest`)*.
  - Test `podman auto-update --dry-run` *(passed with zero auth errors)*.
- [x] 0.3 Audit Zot's live `/blobs` disk usage, current image/tag inventory, and check whether any external LAN/VPN/script consumer outside the repo still hits `registry.baremetalcloud.org:5000` *(6.2G total on 40G volume: 3.5G `_trivy`, ~2.7G actual image blobs — fits comfortably on `de-fsn1` with 68G free on `/dev/sda1` + 50G `/dev/sdb`)*.
- [x] 0.4 Verify Zot's `storage.retention` (`pulledWithin`/`pushedWithin` `720h` AND/OR semantics) against official Zot docs and test `dryRun: true` if changing policy *(verified: logical OR — tags kept if pulled OR pushed within 720h; current policy accepted)*.
- [x] 0.5 Check upstream rate limits/auth requirements for `ghcr.io` and `lscr.io` in Zot `sync` config (currently anonymous; DockerHub & Quay authenticated) *(verified: no hard pull quota like Docker Hub; anonymous OK, `lscr.io` remaps to `ghcr.io` org token bucket — stagger updates away from `:00`)*.
- [x] 0.6 Check whether Woodpecker CI (`co-axm1-ci` agent) requires auth credentials or pulls `ansible-woodpecker:latest` via `auth.json` / Woodpecker secrets during the `:5000` → `:443` switch *(verified in `automation.yml`: `woodpecker-agent` runs as `bmc` over `/run/user/<uid>/podman/podman.sock` with `WOODPECKER_BACKEND: docker`, so Podman uses `bmc`'s persistent `~/.config/containers/auth.json` — no separate Woodpecker secret required for step images)*.
- [x] 0.7 Check whether any container runs Podman as `root` or un-elevated `ansible` user (confirming whether `auth.json` is needed beyond `bmc`) *(verified across `ansible/playbooks/`: zero `podman`/`quadlet_service` tasks run as `root` or `ansible` — all run as `container_user` `bmc`)*.

## 1. Persistent Podman Credentials (`roles/podman/`)

- [x] 1.1 Add declarative persistent `~/.config/containers/auth.json` task & template (with `no_log: true`, `mode: '0600'`, owner/group matching target user, key `registry.baremetalcloud.org`) inside `roles/podman/`, supporting `container_user` (`bmc`) and optional `root` toggle.
- [x] 1.2 Add `roles/podman/tasks/verify.yml` (imported from `tasks/main.yml` with `tags: [verify]`, `when: not ansible_check_mode`) checking `~/.config/containers/auth.json` exists (`0600`) and validating registry login read-only.
- [x] 1.3 Roll out persistent `auth.json` across the fleet via `base.yml` / `roles/podman/`, verify with `/run/user/$UID/containers/auth.json` absent on a canary host first, then fleet-wide.
- [x] 1.4 Remove redundant `podman_login` imports from individual service playbooks (`remote`, `automation`, `knowledge`, `torrent`, `reverse_proxy`, `monitoring`, `security`, `streaming`, `code`, `build_images`, and `base/tasks/main.yml`) once verified.

## 2. Zot Hardening (`registry.yml` & `templates/zot/*`)

- [x] 2.1 Fix permissions in `ansible/playbooks/registry.yml`: `htpass` and `sync-creds.json` → `mode: '0600'`; `config.json` → `mode: '0640'`.
- [x] 2.2 Remove the hardcoded bcrypt hash from `templates/zot/htpass.j2`, rotate the registry password (using a dual-entry transition period so live containers never lose access), use bcrypt cost `>= 10`/`12`, and move DockerHub/Quay inline `!vault` vars out of `registry.yml` into `ansible/inventory/production/host_vars/co-axm1-reg/vault.yml` *(encrypted on bastion and `co-axm1-reg` re-deployed; legacy dual-entry removal & `registry_rbac_enabled: true` cutover pending fleet switch)*.
- [x] 2.3 Add Zot `http.accessControl` RBAC template block splitting read-only `pull` credentials from `builder`/`ci` push+pull credentials *(gated on `registry_rbac_enabled: false` until vaulted `pull`/`builder` creds are added in `2.2`)*.
- [x] 2.4 Lower `log.level` from `"debug"` to `"info"` in `templates/zot/config.json.j2` and use verified auto-updating tag `ghcr.io/project-zot/zot:latest` (`v2.1.24`; no `:v2` tag published) *(retention policy audit tracked in `0.4`)*.
- [x] 2.5 Add read-only Zot verification `post_tasks:` (valid JSON check on `/var/zot/config.json`, `0600`/`0640` file modes, `log.level == 'info'`).
- [x] 2.6 Audit and document Zot backup/recovery expectations (does `/blobs` need backup, or only custom repos since upstream mirrors re-sync on demand?) and record `latest`-tag auto-update recommendations as input to the separate Quadlet overhaul task *(only ~1.1G custom repos matter — reproducible via `build_images.yml`; skip `_trivy` 3.5G + upstream mirrors 1.7G; config/secrets live declaratively in Ansible + encrypted host vault)*.

## 3. Unify Registry Endpoint on Canonical `:443` (`registry.baremetalcloud.org`)

- [x] 3.1 Update `ansible/inventory/production/group_vars/site_co_axm1.yml` and `site_de_fsn1.yml` to `registry_url: '{{ registry_host }}.{{ internet_host }}'`.
- [x] 3.2 Update all playbooks and `code_server/Containerfile.j2` to drop `:5000` and `:443` suffixes (`automation`, `build_images`, `code`, `knowledge`, `remote`, `reverse_proxy`, `security`, `streaming`, `torrent`).
- [x] 3.3 Update all 9 `.woodpecker/*.yaml|yml` pipelines to pull `registry.baremetalcloud.org/ansible-woodpecker:latest`.
- [x] 3.4 Test `build_images.yml` push (large layers) and a Woodpecker CI pipeline over `443` to confirm zero Coraza WAF false positives or upload-size limits *(build push verified live over `:443`)*.
- [x] 3.5 After confirming `:443` pulls/pushes work live, remove the `:5000` server block from `templates/caddy/sites/home-server/zot.caddy.j2` *(stale `harbor.log` → `zot.log` already renamed in both `zot.caddy.j2` files)*.
- [x] 3.6 Check if `ansible/playbooks/templates/caddy/waf/rules/zot.conf.j2` needs any cleanup alongside the `:5000` removal *(already port-agnostic: matches `^/v2/` with `requestBodyAccess=Off`)*.

## 4. Validation, Living Documentation & Archive

- [x] 4.1 Run `ansible-lint --offline ansible/playbooks/` and `ansible-playbook --syntax-check` on all touched playbooks, then apply & run `--tags verify` fleet-wide *(confirmed passing by user on bastion; `scripts/check_registry_refs.sh` passes)*.
- [x] 4.2 Update `README.md` (remove the `:5000` note in Section 2 and align any Zot descriptions/diagrams).
- [x] 4.3 Add reusable helper `scripts/check_registry_refs.sh` to enforce canonical `registry.baremetalcloud.org` references (no `:5000` / `:443`).
- [x] 4.4 Sync `zot-registry` into `openspec/specs/zot-registry/spec.md`, archive `zot-registry-overhaul`, and mark both Zot tasks done in `openspec/ROADMAP.md`.

## 5. Keycloak OIDC Activation (Final Step — After 2.2 & Audits)

> Keep `registry_oidc_enabled: false` until `2.2` credential rotation and fleet verification are complete (servers continue authenticating via `htpass`).

- [x] 5.1 Generate Zot OIDC client secret locally (`openssl rand -base64 32`) and encrypt it with `ansible-vault encrypt_string` in a shared `group_vars` file readable by both `co-axm1-reg` and `de-fsn1-sec`.
- [x] 5.2 Set `registry_oidc_enabled: true` in the same shared `group_vars` file.
- [x] 5.3 Apply `ansible/playbooks/security.yml --limit de-fsn1-sec --ask-vault-pass --ask-become-pass` to register the Zot Keycloak client (`https://registry.baremetalcloud.org/zot/auth/callback/oidc`).
- [x] 5.4 Apply `ansible/playbooks/registry.yml --limit co-axm1-reg --ask-vault-pass --ask-become-pass` to deploy `/var/zot/oidc-credentials.json` (`0600`) and enable `http.auth.openid` + `apikey: true` in Zot.
- [x] 5.5 Verify interactive Keycloak login in the Zot UI (`https://registry.baremetalcloud.org`), verify `htpass` Podman pulls/pushes still work unaffected, and confirm Zot restarts cleanly via Quadlet if needed.

## 6. Second Zot Registry on Hetzner (`de-fsn1`) — Active-Active Sync HA (Conditional Final Step)

> **No Kubernetes** — implement HA strictly via a second standalone Zot Podman container behind Hetzner Caddy using Zot's native `sync` extension, **only if** the `0.3` `/blobs` disk usage audit fits comfortably within Hetzner VPS free storage.

- [x] 6.1 Evaluate `0.3` `/blobs` size and growth rate against `de-fsn1-hv-01` available disk space (confirm headroom for mirrored blobs + `storage.gc` / `retention`) *(approved: 6.2G total / ~2.7G image blobs vs 68G free on `/dev/sda1` + 50G `/dev/sdb`)*.
- [x] 6.2 Provision the `de-fsn1` Zot Incus container and storage volumes via OpenTofu (`infra/environments/vps-hetzner/default/system-containers/registry.tofu`), using non-overlapping subnets and keeping Zot on `trusted` (`10.0.254.13`).
- [x] 6.3 Add `de-fsn1-reg` to Ansible inventory (`registry_servers`) with its own encrypted `host_vars/de-fsn1-reg/vault.yml` *(pushed in `2fb3a01` and updated with peer sync credentials in `793d36d`)*.
- [x] 6.4 Configure peer-to-peer Zot `sync` between `co-axm1-reg` and `de-fsn1-reg` (using `onDemand: true` + `15m` poll for custom repos, avoiding pull loops) and route each AZ's local Caddy to its local Zot first with automatic failover (`lb_policy first`) to the peer AZ.
- [x] 6.5 Verify active-active replication (push to `co-axm1-reg` → pull from `de-fsn1-reg` and vice versa), verify failover when one Zot is stopped, and run `--tags verify` on both hosts *(verified live: `ansible-woodpecker` & `caddy-bmc` synced to `de-fsn1-reg` `/blobs`; stopping `de-fsn1-reg` returned `failover /v2/ -> 401` through Caddy via `co-axm1-reg`, then restarted cleanly)*.
- [x] 6.6 Update `README.md` Mermaid architecture diagrams and service tables to reflect the dual-AZ Zot active-active setup in the same change.
