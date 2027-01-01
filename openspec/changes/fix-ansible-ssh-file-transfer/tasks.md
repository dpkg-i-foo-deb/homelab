# Tasks: Fix Ansible SFTP/SCP File Transfer Fallback Warnings

## 1. Root Cause Confirmation (Read-Only)
- [x] Run `ANSIBLE_DEBUG=1` on a single `template`/`copy` check against `co-axm1-mon` (`10.0.7.10`) from `bmc@bastion` to capture the exact `sftp` and `scp` stderr.
- [x] Check `openssh-sftp-server` status, `/usr/lib/openssh/sftp-server`, and `sudo sshd -T | grep -i subsystem` on `co-axm1-mon`.
- [x] Record the confirmed root cause in `design.md` before applying fixes (`openssh-sftp-server` installed, but `sshd -T | grep -i subsystem` is empty on Debian 13 cloud image).

## 2. Permanent IaC Fix
- [x] Add `openssh-sftp-server` and `Subsystem sftp /usr/lib/openssh/sftp-server` to `infra/environments/cube-server/cloud-init/generic.yml.tftpl` and `infra/environments/vps-hetzner/cloud-init/generic.yml.tftpl`.
- [x] Add declarative `Ensure openssh-sftp-server is installed` and `99-homelab-sftp.conf` drop-in (with `sshd -t` validation before reload) to `roles/base/tasks/ssh.yml`.
- [x] Add read-only SFTP subsystem verification assertion to `roles/base/tasks/verify.yml`.
- [ ] Set explicit `transfer_method = sftp` in `ansible.cfg` `[ssh_connection]` **after** `base.yml` converges once across all hosts (so future regressions fail loudly without blocking initial rollout).

## 3. Fleet Convergence & Verification
- [ ] Run `ansible-lint` and `--syntax-check` on `ansible/playbooks/base.yml`.
- [ ] Run `ansible-playbook ansible/playbooks/base.yml` across `all:!hypervisors` and confirm zero `sftp`/`scp transfer mechanism failed` warnings.
- [ ] Verify `ha-observability-stack` (`monitoring.yml`) is unblocked with zero transfer warnings.
