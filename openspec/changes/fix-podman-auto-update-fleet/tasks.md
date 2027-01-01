# Tasks: Audit & Fix Fleet-Wide Podman Auto-Update and Zot Upstream Sync

## 1. Live Root-Cause Audit (Read-Only)
- [ ] On `co-axm1-media` (`streaming`): inspect `navidrome` running image/digest/labels, `loginctl` linger, `podman-auto-update.timer`, `podman-auto-update.service` status + journal, and `podman auto-update --dry-run`.
- [ ] On `co-axm1-reg` (`registry`): inspect Zot logs for `navidrome` / `thanos` sync errors and check `config.json` upstream sync behavior.
- [ ] Compare `registry.baremetalcloud.org/dockerhub/deluan/navidrome:latest` digest against upstream Docker Hub `deluan/navidrome:latest` (`v0.66.0`).
- [ ] Sample `podman-auto-update.service` status on `de-fsn1` (e.g., `remote`) to determine fleet-wide blast radius.
- [ ] Record exact confirmed root cause(s) in `design.md` before modifying production configs.

## 2. Permanent IaC Fix
- [ ] Fix Zot upstream pull-through cache configuration in `ansible/playbooks/templates/zot/config.json.j2` (and `registry.yml` if needed) so mutable tags revalidate reliably.
- [ ] Harden `roles/podman/tasks/auto_update.yml` (linger, timer, service configuration) and `roles/podman/tasks/verify.yml` (assert linger, `podman-auto-update.service` health, and `podman auto-update --dry-run`).
- [ ] Harden `roles/quadlet_service/tasks/verify.yml` to verify `io.containers.autoupdate=registry` on running containers, not just substring `AutoUpdate=` in the Quadlet file.
- [ ] Fix any other image/auth/registry findings uncovered by the live audit.

## 3. Fleet Convergence & Verification
- [ ] Run `ansible-lint` and `--syntax-check` on affected playbooks (`registry.yml`, `base.yml`, `streaming.yml`).
- [ ] Confirm Navidrome on `co-axm1-media` automatically updates from `0.64.1` → `0.66.0` via `podman-auto-update.service` (not manual image pulls).
- [ ] Confirm every container host across `co-axm1` and `de-fsn1` reports healthy `podman-auto-update` status and zero stale failed units.
- [ ] Update `README.md` if any architectural detail changes and run `python3 scripts/check_readme_sync.py`.
