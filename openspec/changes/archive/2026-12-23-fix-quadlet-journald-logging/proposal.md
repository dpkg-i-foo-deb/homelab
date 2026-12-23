# Proposal: Fix Quadlet & `systemd-journald` Logging Across the Homelab

## Why

On newly provisioned/enrolled Debian 13 Incus containers (`dns-hetzner` and `de-fsn1-reg`), running `journalctl --user -u <service>` as `bmc` returns:

> `No journal files were found.`
> `-- No entries --`

even though `bmc` **is** a member of `systemd-journal` (`bmc adm sudo users systemd-journal`). Meanwhile, older containers (`remote`, `security`) **do** return logs from `journalctl --user`. This makes Quadlet service debugging unreliable and forces root workarounds, breaking observability across both sites.

## Observed Codebase Findings (Read-Only Inspection)

1. **Both cloud-init templates misconfigure `journald.conf`:**
   - `infra/environments/vps-hetzner/cloud-init/generic.yml.tftpl` (lines 50–59) and `infra/environments/cube-server/cloud-init/generic.yml.tftpl` (lines 50–59) write:
     ```ini
     [Journal]
     Storage=volatile
     SystemMaxUse=100M
     ```
   - `SystemMaxUse=` applies only to persistent storage (`/var/log/journal`), NOT volatile storage (`/run/log/journal`, which uses `RuntimeMaxUse=`).
   - With `Storage=volatile`, `systemd-journald` writes logs in `/run/log/journal/<machine-id>/` and on Debian does **not** reliably split/expose per-UID `user-1000.journal` files for `journalctl --user` (or containers differ based on whether `/var/log/journal` was created before/after cloud-init restarted `systemd-journald`).
   - **No Ansible role** currently manages `/etc/systemd/journald.conf.d/` — only cloud-init writes `/etc/systemd/journald.conf` at first boot.
2. **Group membership is owned by the playbook, not `roles/base`:**
   - `ansible/playbooks/base.yml` (lines 12–17) adds `container_user` to `sudo,adm,systemd-journal` directly in the playbook instead of inside `roles/base/`, with no `tasks/verify.yml` assertion confirming journal readability.
3. **`roles/quadlet_service` does not explicitly declare `log_driver`:**
   - `ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/quadlet_service/tasks/quadlet.yml` omits `log_driver` (`journald`), relying on Podman's environment-dependent default (`journald` vs `k8s-file`).
4. **Separate `tmpfs` check needed:**
   - Containers mount `/tmp` and `/var/tmp` as `tmpfs:`; `/run` is always tmpfs, while `/var/log` is on the root disk. Confirm live mount layout and `/var/log/journal` vs `/run/log/journal` across all containers before finalizing storage policy.

## What Changes

1. **Fleet-wide read-only audit** across all `co-axm1` and `de-fsn1` containers (via a reusable script or single standardized command) checking:
   - `Storage=` / `RuntimeMaxUse=` / `SystemMaxUse=` / `SplitMode=` in `journald` config and drop-ins.
   - Existence, ownership, and ACLs of `/run/log/journal/*` and `/var/log/journal/*`.
   - `podman info --format '{{.Host.LogDriver}}'` as `bmc`.
   - Whether `journalctl --user -n 5` works as `bmc` vs `journalctl _UID=1000 -n 5` as `root`.
   - Mountpoints for `/run`, `/var/log`, `/tmp`, `/var/tmp`.
2. **Declarative Debian/Podman/Quadlet logging fix (role-owned):**
   - Manage a drop-in `/etc/systemd/journald.conf.d/10-homelab.conf` in `roles/base/` (aligning `cloud-init/generic.yml.tftpl` on both sites) using valid `systemd-journald` directives (`Storage=volatile` + `RuntimeMaxUse=100M` **or** `Storage=persistent` + `SystemMaxUse=100M` — decided with the user after reviewing the audit — plus explicit `SplitMode=uid` if needed).
   - Move `Ensure users can read journal logs` (`systemd-journal` group membership) out of `ansible/playbooks/base.yml` into `roles/base/`.
   - Explicitly set `log_driver: journald` in `roles/quadlet_service/tasks/quadlet.yml` (so every Quadlet container uses `journald` consistently regardless of Podman defaults).
3. **Read-only verification assertions (`tags: [verify]`):**
   - Add assertions in `roles/base/tasks/verify.yml` verifying `container_user` can read journal entries via `journalctl` without `sudo`/`root`.
   - Add assertions in `roles/quadlet_service` (or `base`) confirming `journald` is the active log driver and `systemd-journald` drop-in is valid.
4. **Resume `zot-registry-overhaul`:** Once `journalctl --user -u zot` works on `de-fsn1-reg`, inspect Zot peer `sync` logs and finish archiving `zot-registry-overhaul`.

## Impact

- **Affected files (during apply):** `infra/environments/{cube-server,vps-hetzner}/cloud-init/generic.yml.tftpl`, `ansible/playbooks/base.yml`, `ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/base/`, `ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/quadlet_service/tasks/quadlet.yml`, and `openspec/ROADMAP.md` (*Ensure `journalctl` captures logs from containers*).
- **Paused changes:** `openspec/changes/zot-registry-overhaul` remains paused until `de-fsn1-reg` journal logging is confirmed fixed.
- **Non-goals:** Do not disable `systemd-journald`, do not require `root` to read user Quadlet logs, and do not modify OVN networking.
