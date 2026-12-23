# Tasks

> **Safety reminder:** Plan only during `/openspec-propose`. Keep Caddy's `:5000` listener active until **every** container and Woodpecker CI pipeline is migrated and verified on `registry.baremetalcloud.org`. Do **not** touch Quadlet layout or `/var/zot` path (separate roadmap tasks). Do **not** print, decrypt, or commit plaintext secrets or vault values.

## 0. Pre-Flight Investigation & User Decisions

- [ ] 0.1 Confirm the 5 open questions in `design.md` (RBAC `pull`/`builder` split, `root` `auth.json` scope, Zot image tag pinning vs `:latest`, Coraza WAF check on large pushes over `:443`, and keeping Caddy as TLS issuer for now).
- [ ] 0.2 Verify Debian 13's Podman version on one low-risk container (e.g., `co-axm1-dns-lab` or `co-axm1-mon`) honors `~/.config/containers/auth.json` (`0600`) fallback when `/run/user/$(id -u bmc)/containers/auth.json` is absent:
  - Test `podman login --get-login registry.baremetalcloud.org`.
  - Test `podman pull` of a homelab image.
  - Test `podman auto-update --dry-run`.
- [ ] 0.3 Audit Zot's live `/blobs` disk usage, current image/tag inventory, and check whether any external LAN/VPN/script consumer outside the repo still hits `registry.baremetalcloud.org:5000`.
- [ ] 0.4 Verify Zot's `storage.retention` (`pulledWithin`/`pushedWithin` `720h` AND/OR semantics) against official Zot docs and test `dryRun: true` if changing policy.
- [ ] 0.5 Check upstream rate limits/auth requirements for `ghcr.io` and `lscr.io` in Zot `sync` config (currently anonymous; DockerHub & Quay authenticated).
- [ ] 0.6 Check whether Woodpecker CI (`co-axm1-ci` agent) requires auth credentials or pulls `ansible-woodpecker:latest` via `auth.json` / Woodpecker secrets during the `:5000` → `:443` switch.
- [ ] 0.7 Check whether any container runs Podman as `root` or un-elevated `ansible` user (confirming whether `auth.json` is needed beyond `bmc`).

## 1. Persistent Podman Credentials (`roles/podman/`)

- [ ] 1.1 Add declarative persistent `~/.config/containers/auth.json` task & template (with `no_log: true`, `mode: '0600'`, owner/group matching target user, key `registry.baremetalcloud.org`) inside `roles/podman/`, supporting `container_user` (`bmc`) and optional `root` toggle.
- [ ] 1.2 Add `roles/podman/tasks/verify.yml` (imported from `tasks/main.yml` with `tags: [verify]`, `when: not ansible_check_mode`) checking `~/.config/containers/auth.json` exists (`0600`) and validating registry login read-only.
- [ ] 1.3 Roll out persistent `auth.json` across the fleet via `base.yml` / `roles/podman/`, verify with `/run/user/$UID/containers/auth.json` absent on a canary host first, then fleet-wide.
- [ ] 1.4 Remove redundant `podman_login` imports from individual service playbooks (`remote`, `automation`, `knowledge`, `torrent`, `reverse_proxy`, `monitoring`, `security`, `streaming`, `code`, `build_images`, and `base/tasks/main.yml`) once verified.

## 2. Zot Hardening (`registry.yml` & `templates/zot/*`)

- [ ] 2.1 Fix permissions in `ansible/playbooks/registry.yml`: `htpass` and `sync-creds.json` → `mode: '0600'`; `config.json` → `mode: '0640'`.
- [ ] 2.2 Remove the hardcoded bcrypt hash from `templates/zot/htpass.j2`, rotate the registry password (using a dual-entry transition period so live containers never lose access), use bcrypt cost `>= 10`/`12`, and move DockerHub/Quay inline `!vault` vars out of `registry.yml` into `ansible/inventory/production/host_vars/co-axm1-reg/vault.yml`.
- [ ] 2.3 *(If approved in 0.1)* Configure Zot `http.accessControl` RBAC splitting read-only `pull` credentials (all workload containers) from `builder`/`ci` push+pull credentials (`build_images.yml` + Woodpecker).
- [ ] 2.4 Lower `log.level` from `"debug"` to `"info"` in `templates/zot/config.json.j2`, tune `storage.retention` to protect custom homelab images (`caddy-bmc`, `code-server-bmc`, `ansible-woodpecker`), and optionally pin Zot's image tag per decision `0.1`.
- [ ] 2.5 Add read-only Zot verification tasks (valid JSON check on `/var/zot/config.json`, `0600`/`0640` file modes, authenticated `https://registry.baremetalcloud.org/v2/` probe, and `/blobs` free disk space check).
- [ ] 2.6 Audit and document Zot backup/recovery expectations (does `/blobs` need backup, or only custom repos since upstream mirrors re-sync on demand?) and record `latest`-tag auto-update recommendations as input to the separate Quadlet overhaul task.

## 3. Unify Registry Endpoint on Canonical `:443` (`registry.baremetalcloud.org`)

- [ ] 3.1 Update `ansible/inventory/production/group_vars/site_co_axm1.yml` and `site_de_fsn1.yml` to `registry_url: '{{ registry_host }}.{{ internet_host }}'`.
- [ ] 3.2 Update all playbooks and `code_server/Containerfile.j2` to drop `:5000` and `:443` suffixes (`automation`, `build_images`, `code`, `knowledge`, `remote`, `reverse_proxy`, `security`, `streaming`, `torrent`).
- [ ] 3.3 Update all 9 `.woodpecker/*.yaml|yml` pipelines to pull `registry.baremetalcloud.org/ansible-woodpecker:latest`.
- [ ] 3.4 Test `build_images.yml` push (large layers) and a Woodpecker CI pipeline over `443` to confirm zero Coraza WAF false positives or upload-size limits.
- [ ] 3.5 After confirming zero `:5000` traffic, remove the `:5000` server block from `templates/caddy/sites/home-server/zot.caddy.j2` and rename stale `harbor.log` → `zot.log` in both `home-server/zot.caddy.j2` and `vps/zot.caddy.j2`.
- [ ] 3.6 Check if `ansible/playbooks/templates/caddy/waf/rules/zot.conf` needs any cleanup alongside the `:5000` removal.

## 4. Validation, Living Documentation & Archive

- [ ] 4.1 Run `ansible-lint --offline ansible/playbooks/` and `ansible-playbook --syntax-check` on all touched playbooks, then apply & run `--tags verify` fleet-wide.
- [ ] 4.2 Update `README.md` (remove the `:5000` note in Section 2 and align any Zot descriptions/diagrams).
- [ ] 4.3 Check `scripts/` for reusable helpers first; save any new reusable audit/verification helper (e.g., checking `:5000` refs or Podman `auth.json` across hosts) in `scripts/` per `AGENTS.md`.
- [ ] 4.4 Sync `zot-registry` into `openspec/specs/zot-registry/spec.md`, archive `zot-registry-overhaul`, and mark both Zot tasks done in `openspec/ROADMAP.md`.
