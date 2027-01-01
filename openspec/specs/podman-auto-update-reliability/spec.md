# podman-auto-update-reliability Specification

## Purpose

Ensures every managed container host running rootless Podman Quadlets reliably auto-updates mutable images through the homelab Zot registry on schedule, with behavioral drift-detecting verification (`loginctl` linger and `podman auto-update --dry-run`) instead of passive timer checks.

## Requirements

### Requirement: Zot upstream pull-through caches serve fresh mutable tags
Zot's `sync` configuration for upstream registries (`docker.io`, `quay.io`, `ghcr.io`, `lscr.io`) SHALL revalidate mutable tags (such as `:latest` and `:stable`) on pull when clients connect to the canonical `registry.baremetalcloud.org` (`:443`) endpoint so upstream security releases are never masked by stale cached manifests.

#### Scenario: New upstream Navidrome release is visible in Zot
- **WHEN** upstream publishes a new digest for `deluan/navidrome:latest` (e.g., `v0.66.0`)
- **THEN** pulling `registry.baremetalcloud.org/dockerhub/deluan/navidrome:latest` returns the new upstream digest without manual cache purging

### Requirement: Podman auto-update runs successfully across the entire fleet
Every container host running rootless Podman Quadlets SHALL have `loginctl` linger enabled for `container_user`, valid persistent registry credentials in `~/.config/containers/auth.json`, an enabled and active `podman-auto-update.timer`, and valid `AutoUpdate=` configuration (omitting `AutoUpdate=registry` via `auto_update_strategy: 'none'` on immutable `@sha256:` digest-pinned images).

#### Scenario: Auto-update upgrades outdated containers without manual intervention
- **WHEN** `podman-auto-update.service` runs on `co-axm1-media` with Navidrome `v0.64.1` running and `v0.66.0` available upstream
- **THEN** Podman pulls `v0.66.0`, recreates the `navidrome` container cleanly, reports `Result=success`, and leaves the running container on `v0.66.0`

### Requirement: Verification checks real update health, not just timer state
`roles/podman/tasks/verify.yml` SHALL assert `loginctl` linger is enabled and execute `podman auto-update --dry-run` (`rc == 0`) as a behavioral check against every container's configured registry URL, auth, TLS, and image reference. `roles/quadlet_service/tasks/verify.yml` SHALL verify the declared `AutoUpdate=` strategy and forbid `AutoUpdate=registry` on `@sha256:` digest-pinned images.

#### Scenario: Failed auto-update check fails verification
- **WHEN** `podman auto-update --dry-run` exits non-zero (e.g., unreachable registry/port, auth mismatch, TLS/DNS error, or tag+digest error) on any host
- **THEN** `roles/podman/tasks/verify.yml` fails with the offending host and stderr summary
