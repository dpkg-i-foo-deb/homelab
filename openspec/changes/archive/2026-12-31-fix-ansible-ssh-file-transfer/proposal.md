# Proposal: Fix Ansible SFTP/SCP File Transfer Fallback Warnings Fleet-Wide

## Why

During playbook runs across multiple newly provisioned Debian 13 (`trixie`) system containers (`co-axm1-db-01`, `de-fsn1-db-01`, `co-axm1-mon`, `de-fsn1-mon`), Ansible repeatedly emits:

```text
[WARNING]: sftp transfer mechanism failed on [<ip>]. Use ANSIBLE_DEBUG=1 to see detailed information
[WARNING]: scp transfer mechanism failed on [<ip>]. Use ANSIBLE_DEBUG=1 to see detailed information
```

This forces Ansible's `smart` transfer mode to silently fall back to `piped` (`dd`/`cat` over SSH stdin) for every file/template transfer. It adds latency, hides real SSH subsystem misconfigurations, risks fragile transfers on binary/large files or special permissions, and violates our zero-drift IaC principle.

## What Changes

1. **Confirm exact live root cause** (read-only diagnostic on `bmc@bastion` and one affected container) before mutating configs:
   - Check `openssh-sftp-server` package presence, `sshd -T` `subsystem` line, non-interactive shell stdout cleanliness, and `ANSIBLE_DEBUG=1` stderr on a single `template` task.
2. **Enforce working SFTP (and OpenSSH 9+ SCP-over-SFTP) fleet-wide in IaC:**
   - Add `openssh-sftp-server` explicitly to both `infra/environments/{cube-server,vps-hetzner}/cloud-init/generic.yml.tftpl` and ensure `Subsystem sftp` is enabled in `sshd_config.d/99-homelab.conf` (preserving Debian defaults).
   - Ensure `roles/base` declaratively enforces `openssh-sftp-server` is installed, `Subsystem sftp` is configured, and any non-interactive shell noise (if found) is eliminated.
   - Add a read-only check in `roles/base/tasks/verify.yml` verifying SFTP subsystem availability and clean transfer capability so this never silently regresses.
   - Explicitly configure `ansible.cfg` `[ssh_connection]` `transfer_method` (after confirming SFTP works cleanly across the fleet) instead of silently falling back via `smart`.

## Capabilities

### New Capabilities
- `ansible-ssh-transfer`: Ensures every managed host supports clean, warning-free Ansible SFTP file transfers with explicit IaC enforcement and drift verification.

### Modified Capabilities
- None.

## Impact

- **OpenTofu cloud-init:** `infra/environments/cube-server/cloud-init/generic.yml.tftpl`, `infra/environments/vps-hetzner/cloud-init/generic.yml.tftpl`.
- **Ansible:** `ansible.cfg`, `ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/base/` (tasks + `tasks/verify.yml`).
- **Docs:** No network/service topology changes — `README.md` diagrams unaffected (run `python3 scripts/check_readme_sync.py` if any file changes topology).
- **Unblocks:** `ha-observability-stack` (`monitoring.yml`) once resolved.
