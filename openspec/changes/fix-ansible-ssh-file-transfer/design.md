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
- `/etc/ssh/sshd_config.d/99-homelab.conf` and `99-homelab-sftp.conf` **both exist**.
- **`/etc/ssh/sshd_config` contains neither `Include /etc/ssh/sshd_config.d/*.conf` nor `Subsystem sftp`!**

As a result, `sshd` was completely ignoring **every** drop-in in `/etc/ssh/sshd_config.d/` (both `99-homelab.conf` hardening and `99-homelab-sftp.conf`). Because OpenSSH 10.0 uses **SFTP as the default protocol for `scp` too**, having no active `Subsystem sftp` directive causes **both** `sftp` and `scp` to fail on newly provisioned Debian 13 containers, forcing Ansible's `smart` transfer mode to silently fall back to `piped`.

## Permanent Fleet-Wide Fix

1. **Cloud-init (`infra/environments/{cube-server,vps-hetzner}/cloud-init/generic.yml.tftpl`):**
   - Explicitly add `openssh-sftp-server` to `packages:`.
   - Add `Subsystem sftp /usr/lib/openssh/sftp-server` to `/etc/ssh/sshd_config.d/99-homelab.conf`.
   - Ensure `Include /etc/ssh/sshd_config.d/*.conf` is prepended to `/etc/ssh/sshd_config` (and validated + reloaded) in `runcmd:` so new containers load all drop-ins on first boot.
2. **Role-owned Ansible fix (`roles/base`):**
   - Add declarative `Ensure openssh-sftp-server is installed` (`ansible.builtin.apt`, `state: present`).
   - Add declarative `Ensure /etc/ssh/sshd_config includes drop-in directory` (`ansible.builtin.lineinfile`, `insertbefore: BOF`).
   - Add declarative `Ensure OpenSSH SFTP subsystem drop-in is present when missing` (`99-homelab-sftp.conf`), validate with `sshd -t` before reloading `ssh`, and `flush_handlers` before `verify.yml`.
   - Add read-only check in `roles/base/tasks/verify.yml` asserting `sshd -T` reports an active `subsystem sftp` line (failing fast rather than allowing silent fallback to `piped`).
3. **`ansible.cfg`:**
   - **Keep default `transfer_method = smart`** (do **not** pin `transfer_method = sftp`): operator explicitly wants fallback warnings visible if SFTP ever regresses in the future.
