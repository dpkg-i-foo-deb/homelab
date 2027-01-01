# Design: Fix Ansible SFTP/SCP File Transfer Fallback Warnings

## Context & Observed Facts

- The warning occurred on **newly provisioned Debian 13 (`trixie`) cloud containers**:
  - `co-axm1-db-01` (`10.0.3.10`)
  - `de-fsn1-db-01` (`10.0.250.10`)
  - `co-axm1-mon` (`10.0.7.10`)
  - `de-fsn1-mon` (`10.0.255.10`)
- `ansible.cfg` sets:
  - `pipelining = True`
  - `ssh_args = -o ControlMaster=auto -o ControlPersist=60s -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null`
  - No explicit `transfer_method` (defaults to `smart`: tries `sftp` → `scp` → `piped`).
- `infra/environments/{cube-server,vps-hetzner}/cloud-init/generic.yml.tftpl` installs `openssh-server` (does **not** explicitly list `openssh-sftp-server`) and writes `/etc/ssh/sshd_config.d/99-homelab.conf` (does **not** declare `Subsystem sftp`).

## Confirmed Root Cause (2026-12-31, `co-axm1-mon`)

Live read-only diagnostic on `co-axm1-mon` (`images:debian/trixie/cloud`, OpenSSH `1:10.0p1-7+deb13u4`):
- `openssh-sftp-server` **is installed** (`ii  openssh-sftp-server 1:10.0p1-7+deb13u4 amd64`).
- `/usr/lib/openssh/sftp-server` **exists and is executable** (`-rwxr-xr-x 1 root root 162000`).
- **`sshd -T | grep -i subsystem` returns EMPTY.**

Because OpenSSH 10.0 uses **SFTP as the default protocol for `scp` too**, having no `Subsystem sftp` directive active in `sshd` causes **both** `sftp` and `scp` to fail on every container built from `generic.yml.tftpl`, forcing Ansible's `smart` transfer mode to silently fall back to `piped`.

## Permanent Fleet-Wide Fix

1. **Cloud-init (`infra/environments/{cube-server,vps-hetzner}/cloud-init/generic.yml.tftpl`):**
   - Explicitly add `openssh-sftp-server` to `packages:`.
   - Add `Subsystem sftp /usr/lib/openssh/sftp-server` (or `internal-sftp`) to `/etc/ssh/sshd_config.d/99-homelab.conf` so new containers boot SFTP-ready immediately.
2. **Role-owned Ansible fix (`roles/base`):**
   - Add declarative `Ensure openssh-sftp-server is installed` (`ansible.builtin.apt`, `state: present`).
   - Add declarative `Ensure OpenSSH SFTP subsystem is configured` (`ansible.builtin.copy` drop-in `/etc/ssh/sshd_config.d/99-homelab-sftp.conf` or `lineinfile`, validating with `sshd -t` before reloading `sshd`).
   - Add read-only check in `roles/base/tasks/verify.yml` asserting `sshd -T` reports an active `subsystem sftp` line (failing fast rather than allowing silent fallback to `piped`).
3. **`ansible.cfg`:**
   - Once `base.yml` converges across all hosts with zero warnings, set explicit `transfer_method = sftp` under `[ssh_connection]` so any future SFTP regression fails **loudly** instead of silently falling back to `piped`.
