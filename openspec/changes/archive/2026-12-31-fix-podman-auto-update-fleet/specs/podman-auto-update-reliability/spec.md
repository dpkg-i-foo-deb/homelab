## ADDED Requirements

### Requirement: Zot upstream pull-through caches serve fresh mutable tags
Zot's `sync` configuration for upstream registries (`docker.io`, `quay.io`, `ghcr.io`, `lscr.io`) SHALL revalidate mutable tags (such as `:latest` and `:stable`) on a bounded schedule or on pull so upstream security releases are never masked by stale cached manifests.

#### Scenario: New upstream Navidrome release is visible in Zot
- **WHEN** upstream publishes a new digest for `deluan/navidrome:latest` (e.g., `v0.66.0`)
- **THEN** pulling `registry.baremetalcloud.org/dockerhub/deluan/navidrome:latest` returns the new upstream digest without manual cache purging

### Requirement: Podman auto-update runs successfully across the entire fleet
Every container host running rootless Podman Quadlets SHALL have `loginctl` linger enabled for `container_user`, valid persistent registry credentials in `~/.config/containers/auth.json`, an enabled and active `podman-auto-update.timer`, and a healthy `podman-auto-update.service` that can execute updates non-interactively.

#### Scenario: Auto-update upgrades outdated containers without manual intervention
- **WHEN** `podman-auto-update.service` runs on `co-axm1-media` with Navidrome `v0.64.1` running and `v0.66.0` available upstream
- **THEN** Podman pulls `v0.66.0`, recreates the `navidrome` container cleanly, reports `Result=success`, and leaves the running container on `v0.66.0`

### Requirement: Verification checks real update health, not just timer state
`roles/podman/tasks/verify.yml` and `roles/quadlet_service/tasks/verify.yml` SHALL verify actual auto-update operability (linger enabled, `podman-auto-update.service` last result not failed, `AutoUpdate=registry` recognized by Podman) so silent update failures are caught immediately by Ansible.

#### Scenario: Failed auto-update service fails verification
- **WHEN** `podman-auto-update.service` exits non-zero (e.g., auth failure, stale registry failure, TLS/DNS error) on any host
- **THEN** `roles/podman/tasks/verify.yml` fails with the offending host and unit status/journal summary
