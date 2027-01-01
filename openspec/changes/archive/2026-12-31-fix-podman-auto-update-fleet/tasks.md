# Tasks: Audit & Fix Fleet-Wide Podman Auto-Update and Zot Upstream Sync

## 1. Live Root-Cause Audit (Read-Only)
- [x] On `co-axm1-media` (`streaming`): inspect `navidrome` running image/digest/labels, `loginctl` linger, `podman-auto-update.timer`, `podman-auto-update.service` status + journal, and `podman auto-update --dry-run`.
- [x] On `co-axm1-reg` (`registry`): inspect Zot logs — confirmed `onDemand: true` is actively refreshing repositories when reached on `:443`.
- [x] Compare `registry.baremetalcloud.org/dockerhub/deluan/navidrome:latest` digest against upstream — confirmed `streaming` was still dialing retired `:5000`.
- [x] Audit fleet-wide blast radius via `base.yml --tags verify` (`podman auto-update --dry-run`) — caught stale `:5000` on `co-axm1-ci` and `co-axm1-code`, and stale `:443` auth mismatch on `de-fsn1-km`.
- [x] Record exact confirmed root cause(s) in `design.md` before modifying production configs.

## 2. Permanent IaC Fix
- [x] Confirm Zot `config.json.j2` upstream pull-through cache works as-is once clients dial canonical `registry.baremetalcloud.org` (`:443`).
- [x] Harden `roles/podman/tasks/verify.yml` to assert `loginctl` linger (`yes`) and behavioral `podman auto-update --dry-run` (`rc == 0`).
- [x] Support `auto_update_strategy: 'none'` in `roles/quadlet_service/tasks/quadlet.yml` (fixing YAML literal `|` block scalars for `[Service]`/`[Install]`) and harden `roles/quadlet_service/tasks/verify.yml` to forbid `AutoUpdate=registry` on `@sha256:` digest pins (no hardcoded legacy `:5000` port check).
- [x] Set `auto_update_strategy: 'none'` on digest-pinned `immich_postgres` and `redis` in `ansible/playbooks/streaming.yml`.

## 3. Fleet Convergence & Verification
- [x] Re-deploy drifted stacks (`streaming.yml`, `automation.yml`, `knowledge.yml`, `code.yml`).
- [x] Confirm Navidrome on `co-axm1-media` updated from `0.64.1` → `0.66.0`.
- [x] Confirm `ansible-playbook ansible/playbooks/base.yml --tags verify` passes across the fleet.
- [x] Run `python3 scripts/check_readme_sync.py` (`OK (22 managed hosts, all peerings & endpoints verified).`).
