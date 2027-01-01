# Proposal: Audit & Fix Fleet-Wide Podman Auto-Update and Zot Upstream Sync

## Why

**Security Incident (2026-12-31):** Navidrome on `co-axm1-media` (`streaming`) is still running **`v0.64.1`**, while upstream released **`v0.66.0`** last week fixing **nine security vulnerabilities (two High)**.

Previously archived changes (`2026-12-23-quadlet-auto-update-audit` and `2026-12-23-zot-registry-overhaul`) are therefore **untrusted** and must be fully audited end-to-end:
- In `ansible/playbooks/templates/zot/config.json.j2`, **none** of the upstream pull-through caches (`docker.io`, `quay.io`, `ghcr.io`, `lscr.io`) set `pollInterval`, and `storage.retention` keeps tags pulled within `720h` (30 days).
- In `roles/podman/tasks/verify.yml`, verification only checks that `podman-auto-update.timer` is `enabled` and `active` — it **never** verifies that `podman-auto-update.service` actually ran and succeeded (`Result=success`), nor that `podman auto-update --dry-run` works cleanly.
- In `roles/quadlet_service/tasks/verify.yml`, verification only greps `'AutoUpdate='` in the unit file — not that Podman actually sees the container as auto-updatable.
- During the paused `ha-observability-stack` change, pulling `registry.baremetalcloud.org/quay/thanos/thanos:latest` returned `repository name not known to registry`, raising further doubt about Zot upstream `onDemand` sync health.

## What Changes

1. **Read-only live root-cause audit** across:
   - `co-axm1-media` (`navidrome` running image digest, Quadlet unit, `podman-auto-update.timer` / `podman-auto-update.service` status & journal, `podman auto-update --dry-run`, `auth.json` lookup, `loginctl` linger).
   - `co-axm1-reg` and `de-fsn1-reg` (Zot logs, upstream sync status for `dockerhub/deluan/navidrome:latest` vs. Docker Hub upstream digest, Zot `config.json` active settings).
   - Sample of other fleet containers to determine whether the outage is Navidrome-specific or fleet-wide.
2. **Codebase audit & permanent fix** (after confirming exact live root cause):
   - Fix Zot upstream pull-through cache refresh semantics (e.g., verify how Zot v2 handles `onDemand` + `pollInterval` / digest revalidation + retention) so `:latest` / `:stable` tags never go stale for 30 days.
   - Harden `roles/podman/` (`auto_update.yml` + `verify.yml`) so Ansible asserts **both** that the timer is active **and** that `podman-auto-update.service` succeeds cleanly (no auth errors, no silent failures, proper `linger` assertion).
   - Harden `roles/quadlet_service/tasks/verify.yml` to verify Podman recognizes `AutoUpdate=registry` via `podman auto-update --dry-run` (or unit label inspection), not just a substring match.
   - Confirm every container image tag across playbooks actually exists upstream and in Zot (including fixing `thanos` when `ha-observability-stack` resumes).

## Capabilities

### New Capabilities
- `podman-auto-update-reliability`: End-to-end guarantee that upstream image updates propagate cleanly through Zot to every managed Podman Quadlet container on schedule, with drift-detecting verification of actual update execution (not merely timer state).

### Modified Capabilities
- None (existing `quadlet-auto-update` / `zot-registry` assumptions are superseded pending audit).

## Impact

- **Zot Registry:** `ansible/playbooks/templates/zot/config.json.j2`, `ansible/playbooks/registry.yml`.
- **Ansible Roles:** `roles/podman/` (`auto_update.yml`, `auth.yml`, `verify.yml`), `roles/quadlet_service/tasks/verify.yml`.
- **Fleet Verification:** Every container host running rootless Podman Quadlets (`co-axm1-media` first, then full `all:!hypervisors` audit).
- **Paused Change:** `ha-observability-stack` remains paused on `feat/propose-ha-observability` until this incident is resolved and archived.
