# zot-registry Specification

## Purpose

Standardizes the homelab Zot container registry on a single canonical HTTPS endpoint (`registry.baremetalcloud.org` on port `443`), replaces ephemeral per-playbook `podman login` calls with persistent Podman-native `~/.config/containers/auth.json` credentials, hardens Zot configuration/secrets/RBAC/retention without entering Quadlet overhaul scope, and adds read-only verification guarding against regressions.

## Requirements

### Requirement: Single canonical HTTPS endpoint serves all registry clients without port 5000
Every Ansible playbook, inventory variable, Containerfile, and Woodpecker CI pipeline SHALL reference `registry.baremetalcloud.org` (implicit HTTPS `:443`) instead of `:5000` or explicit `:443`, and `co-axm1-proxy` (Caddy) SHALL stop listening on port `5000` once all callers are migrated and verified.

#### Scenario: Internal, cloud, LAN, VPN, and CI clients pull from the same URL
- **WHEN** `site_co_axm1.yml`, `site_de_fsn1.yml`, playbooks, `code_server/Containerfile.j2`, and `.woodpecker/*.yaml|yml` are migrated
- **THEN** zero references to `registry.baremetalcloud.org:5000` or `registry.baremetalcloud.org:443` remain in `ansible/` or `.woodpecker/`, while Zot itself continues listening internally on `10.0.0.14:5000` behind Caddy (`443`)

#### Scenario: Caddy port 5000 listener is retired only after zero-downtime verification
- **WHEN** all playbooks and Woodpecker pipelines have passed pull and push tests over `443` (including `build_images.yml` large-blob pushes under Coraza WAF)
- **THEN** the `:5000` server block is removed from `templates/caddy/sites/home-server/zot.caddy.j2`, and both `zot.caddy.j2` files log to `zot.log` instead of the stale `harbor.log` filename

### Requirement: Podman registry credentials persist across reboots without recurring podman login tasks
`roles/podman/` SHALL declaratively manage persistent `~/.config/containers/auth.json` (`mode: '0600'`) for `container_user` (`bmc`) — and optionally `root` / `ansible` where enabled — using the canonical `registry.baremetalcloud.org` key so no service playbook needs a recurring `podman_login` task.

#### Scenario: Pulls and auto-updates succeed with empty XDG_RUNTIME_DIR
- **WHEN** `/run/user/$UID/containers/auth.json` does not exist (e.g., immediately after reboot)
- **THEN** `podman login --get-login registry.baremetalcloud.org`, `podman pull`, and `podman auto-update --dry-run` authenticate cleanly using `~/.config/containers/auth.json` (`0600`)

#### Scenario: Role-owned verification guards persistent auth hygiene
- **WHEN** `roles/podman/tasks/verify.yml` runs (with `tags: [verify]`, not check mode)
- **THEN** it asserts `~/.config/containers/auth.json` exists with owner/group matching the target user and mode `0600` (not group/world-readable), and confirms registry authentication works read-only

### Requirement: Zot configuration, secrets, and access control follow least-privilege hardening
`ansible/playbooks/registry.yml` and `templates/zot/*` SHALL store secrets securely, eliminate hardcoded credentials from git, use production-appropriate logging, and protect custom homelab images from unintended retention eviction.

#### Scenario: Zot config and credential files use restrictive permissions and Vault storage
- **WHEN** `registry.yml` deploys Zot configuration and authentication files
- **THEN** `/var/zot/htpass` and `/var/zot/sync-creds.json` are owned by `{{ container_user }}` with mode `0600` (never `0755`), `/var/zot/config.json` uses mode `0640`, no hardcoded bcrypt hash exists in `templates/zot/htpass.j2`, and DockerHub/Quay sync credentials live in `host_vars/co-axm1-reg/vault.yml` rather than inline in `registry.yml`

#### Scenario: Production logging and retention policy protect custom images
- **WHEN** `templates/zot/config.json.j2` is rendered
- **THEN** `log.level` is `"info"` (not `"debug"`), and `storage.retention` policies do not evict pinned custom homelab repositories (`caddy-bmc`, `code-server-bmc`, `ansible-woodpecker`) purely due to inactivity within 30 days

#### Scenario: Read-only Zot verification validates health and storage
- **WHEN** `registry.yml` runs (not check mode)
- **THEN** verification confirms `/var/zot/config.json` is valid JSON, secret file permissions are `0600`, an authenticated request to `https://registry.baremetalcloud.org/v2/` succeeds, and `/blobs` has adequate free disk space

### Requirement: Change stays within non-Quadlet scope and respects architecture constraints
This change SHALL NOT overhaul systemd Quadlet units, migrate `/var/zot` to `~/.config/zot`, deploy Kubernetes, or replace Caddy as the central TLS issuer (each is tracked separately in `openspec/ROADMAP.md`).
