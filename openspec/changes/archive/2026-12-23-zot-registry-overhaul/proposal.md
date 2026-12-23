# Proposal

## Why

The homelab's container registry (**Zot** on `co-axm1-reg`, `10.0.0.14`) is critical infrastructure pulled by nearly every workload and all 9 Woodpecker CI pipelines. A read-only audit revealed several fragility and security issues:

1. **Fragmented registry URLs (`:5000` vs `:443` vs bare hostname):**
   - `site_co_axm1.yml`, `automation.yml`, `torrent.yml`, `reverse_proxy.yml` (home), `streaming.yml`, `code.yml`, `build_images.yml`, `code_server/Containerfile.j2`, and all 9 `.woodpecker/*.yaml|yml` files use `registry.baremetalcloud.org:5000`.
   - `site_de_fsn1.yml`, `remote.yml`, `knowledge.yml`, and `security.yml` use `registry.baremetalcloud.org:443`.
   - `monitoring.yml` and `reverse_proxy.yml` (VPS) use `registry.baremetalcloud.org`.
   - In reality, `co-axm1-proxy`'s `:443` Caddy block **already** proxies all Zot paths (`/v2/*`, `/service/*`, `/c/*`, UI) to `http://10.0.0.14:5000` with valid Let's Encrypt TLS, making Caddy's `:5000` listener redundant and breaking LAN/VPN clients that only forward `:443`.
2. **Ephemeral Podman logins across the fleet:**
   - Every playbook repeats a `podman_login` task because Linux Podman stores logins in **`${XDG_RUNTIME_DIR}/containers/auth.json`** (`/run/user/$UID/containers/auth.json`, **tmpfs — wiped on reboot**).
   - Official `containers-auth.json(5)` confirms Podman falls back on read to **`${XDG_CONFIG_HOME}/containers/auth.json`** (`~/.config/containers/auth.json`, persistent across reboots) for pulls, builds, and `podman auto-update`.
3. **Zot configuration & secret-hygiene gaps (non-Quadlet scope):**
   - `ansible/playbooks/registry.yml` templates `/var/zot/config.json`, `/var/zot/htpass`, and `/var/zot/sync-creds.json` with **`mode: '0755'`** (world-readable and executable!).
   - `templates/zot/htpass.j2` commits a **hardcoded bcrypt hash** (cost factor `05`) directly in git.
   - `registry.yml` embeds inline `!vault` secrets for DockerHub and Quay sync credentials.
   - `templates/zot/config.json.j2` runs with `"level": "debug"` in production, uses a single shared read/write user (no RBAC), and has no read-only Ansible `verify.yml` assertions or documented retention/GC safety checks.
   - Both `zot.caddy.j2` files still write access logs to a stale `harbor.log` filename.

## What Changes

- **Unify every registry reference on canonical HTTPS `registry.baremetalcloud.org` (port `443` implicit):**
  - Remove Caddy's redundant `:5000` listener from `templates/caddy/sites/home-server/zot.caddy.j2` (keep Zot itself listening internally on `10.0.0.14:5000` behind Caddy).
  - Standardize `registry_url`, playbooks, `code_server/Containerfile.j2`, and all `.woodpecker/*.yaml|yml` pipelines to `registry.baremetalcloud.org` (dropping both `:5000` and redundant `:443`).
  - Update `README.md` (and `co-axm1-lan-ingress` notes if needed) to remove the `:5000` exception.
- **Persistent Podman credentials (no recurring `podman login` task):**
  - Manage persistent `~/.config/containers/auth.json` (`mode: '0600'`) declaratively in `roles/podman/` for `container_user` (`bmc`), `root` (optional/configurable), and `ansible` (only where needed — normally Ansible uses `become_user`), verifying fallback read behavior on Debian 13's Podman version with `/run/user/$UID/containers/auth.json` absent.
  - Eliminate redundant `podman_login` imports from individual service playbooks once verified fleet-wide.
- **Harden Zot configuration & credentials (strictly non-Quadlet):**
  - Tighten file modes (`0600` on `htpass` and `sync-creds.json`; `0640`/`0644` on `config.json`).
  - Remove the hardcoded bcrypt hash from `templates/zot/htpass.j2` and generate/vault credentials properly (rotating the registry password + bcrypt cost `>=10`/`12`).
  - Evaluate splitting Zot auth into least-privilege **`pull` (read-only)** vs **`ci`/`builder` (push+pull)** users via Zot `accessControl`.
  - Lower Zot `log.level` from `"debug"` to `"info"`, audit `storage.retention` (`pulledWithin`/`pushedWithin` `720h` AND/OR semantics), audit `sync` upstream rate limits/creds (DockerHub, Quay, GHCR, LSCR), and rename stale `harbor.log` → `zot.log` in both `zot.caddy.j2` files.
  - Add a role-owned read-only `tasks/verify.yml` check (config JSON validity, file perms, authenticated `/v2/` probe, `/blobs` free-space threshold).
  - Document an upgrade/image-pinning strategy for `ghcr.io/project-zot/zot:latest` and record research items for `latest`-tag auto-updates (deferred to the Quadlet overhaul).

### Out of Scope

- **Quadlet refactoring** (`.image`, `.volume`, systemd restart semantics, journald driver) — tracked separately in `openspec/ROADMAP.md`.
- **Migrating `/var/zot` to `~/.config/zot`** — tracked separately in the new XDG `~/.config` roadmap task (do not conflate directory migration with this delicate registry overhaul).
- **Standalone FOSS Let's Encrypt DNS-01 (Cloudflare) certificate issuer** — tracked separately as a new evaluation task in `openspec/ROADMAP.md`.
- **Kubernetes** (forbidden by architecture constraints) — HA, if pursued later, uses Caddy + Podman across Incus servers.
- **Migrating inline `!vault` secrets globally** — only Zot's own `sync-creds` / `htpass` secrets are scoped here; fleet-wide migration remains a separate roadmap task.

## Capabilities

### New Capabilities
- `zot-registry`: Canonical HTTPS registry endpoint (`registry.baremetalcloud.org`), persistent `~/.config/containers/auth.json` credential management, Zot config/auth/RBAC/retention hardening, stale log cleanup, and read-only verification.

### Modified Capabilities
- *(None — `co-axm1-lan-ingress` notes `:5000` only as historical context; updating its wording during archive is optional.)*

## Impact

- **Files planned to change (during apply, not this proposal):**
  - `ansible/playbooks/templates/caddy/sites/home-server/zot.caddy.j2` & `vps/zot.caddy.j2`
  - `ansible/inventory/production/group_vars/site_co_axm1.yml` & `site_de_fsn1.yml`
  - `ansible/playbooks/{automation,build_images,code,knowledge,monitoring,registry,remote,reverse_proxy,security,streaming,torrent}.yml`
  - `ansible/playbooks/templates/code_server/Containerfile.j2`
  - `ansible/playbooks/templates/zot/{config.json.j2,htpass.j2}`
  - `ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/podman/` (persistent auth task + `tasks/verify.yml`)
  - `.woodpecker/*.yaml` & `.woodpecker/deploy-site.yml`
  - `README.md` (remove `:5000` note)
- **Zero OpenTofu / OVN network changes required** — `co-axm1-dns-lab` already resolves `registry.baremetalcloud.org` → `10.0.5.10`, and `co-axm1-proxy` already listens on `443` with valid TLS!
- **Delicate transition:** Woodpecker CI pulls `ansible-woodpecker:latest` from the registry for all 9 pipelines, so keep Caddy's `:5000` listener active during **Phase 2–3** until **every** container and Woodpecker pipeline is migrated and verified on `registry.baremetalcloud.org` (zero-downtime parallel cutover!).
