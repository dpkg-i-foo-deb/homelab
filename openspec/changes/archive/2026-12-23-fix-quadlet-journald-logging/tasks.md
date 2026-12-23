# Tasks

> Keep `openspec/changes/zot-registry-overhaul` paused until `de-fsn1-reg` journal logging works cleanly.

## 0. Audit & Storage Decision

- [x] 0.1 Confirm root cause (`systemd/systemd#2744`: `SplitMode=uid` does not split `user-1000.journal` under `Storage=volatile`, plus cloud-init `SystemMaxUse=100M` mismatch).
- [x] 0.2 Approve RAM-only zero-workaround architecture: mount `/var/log/journal` as `tmpfs:` in OpenTofu + `Storage=persistent`, `SplitMode=uid`, `SystemMaxUse=100M` in `roles/base/` and both `cloud-init/generic.yml.tftpl` templates.

## 1. Reusable Audit Helper & Role-Owned Logging Fix

- [x] 1.1 Save reusable zero-secret audit script `scripts/audit_journald_quadlet.sh` (per `AGENTS.md` `scripts/` rule).
- [x] 1.2 Move `Ensure users can read journal logs` (`systemd-journal` group membership) from `ansible/playbooks/base.yml` into `roles/base/tasks/journald.yml`.
- [x] 1.3 Deploy declarative `/etc/systemd/journald.conf.d/10-homelab.conf` from `roles/base/` (`Storage=persistent`, `SplitMode=uid`, `SystemMaxUse=100M`) with `handlers/main.yml` (`systemd-tmpfiles --create --prefix /var/log/journal` + restart `systemd-journald`).
- [x] 1.4 Add `tmpfs:` disk device at `/var/log/journal` to all 17 managed container `.tofu` files across `cube-server` and `vps-hetzner`, and update both `cloud-init/generic.yml.tftpl` templates to match `roles/base/`.
- [x] 1.5 Explicitly set `log_driver: "{{ quadlet_service_definition.log_driver | default('journald') }}"` in `roles/quadlet_service/tasks/quadlet.yml`.

## 2. Verification Assertions & Fleet Rollout

- [x] 2.1 Add read-only `tags: [verify]` assertions (`when: not ansible_check_mode`) in `roles/base/tasks/verify.yml` confirming drop-in exists, `/var/log/journal` is mounted on `tmpfs`, and `journalctl --user -n 1` works as `bmc`.
- [x] 2.2 Validate OpenTofu (`tofu validate`) and Ansible (`ansible-lint --offline`, `--syntax-check`).
- [x] 2.3 Roll out `/var/log/journal` `tmpfs:` device **one container at a time** (Incus rejects hot-plugging `tmpfs:` on running instances):
  - **Canary (`de-fsn1-reg`):** `incus stop registry` → `tofu apply -target=module.default.module.system_containers.incus_instance.registry` → `base.yml --limit de-fsn1-reg` → verified `journalctl -xeu zot --user` as `bmc`.
  - **Remaining `de-fsn1` waves** (all converged; `dns-hetzner` fixed with `journalctl --flush`).
  - **Remaining `co-axm1` waves** (all converged including `bastion`, `dns-vpn`, and `dns-homelab`).

## 3. Archive & Resume `zot-registry-overhaul`

- [x] 3.1 Mark *Ensure `journalctl` captures logs from containers* complete in `openspec/ROADMAP.md`.
- [x] 3.2 Sync `openspec/specs/quadlet-logging/spec.md`, archive `fix-quadlet-journald-logging`, and resume `openspec/changes/zot-registry-overhaul` (inspecting Zot peer `sync` logs as `bmc`!).
