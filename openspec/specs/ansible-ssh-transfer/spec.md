# ansible-ssh-transfer Specification

## Purpose

Ensures every managed Debian host supports clean, warning-free Ansible SFTP file transfers (and OpenSSH 9+/10+ SCP-over-SFTP) with explicit `Include /etc/ssh/sshd_config.d/*.conf` and `Subsystem sftp` enforcement in cloud-init and `roles/base`, plus read-only drift verification.

## Requirements

### Requirement: Managed hosts support warning-free Ansible SFTP file transfers
Every managed Debian host (`all:!hypervisors`, and hypervisors where applicable) SHALL have `openssh-sftp-server` installed, `/etc/ssh/sshd_config` including `/etc/ssh/sshd_config.d/*.conf`, an active `Subsystem sftp` configuration in OpenSSH, and clean non-interactive SSH output so Ansible transfers files via `sftp` without falling back to `scp` or `piped`.

#### Scenario: Template and copy tasks complete with zero transfer warnings
- **WHEN** an Ansible playbook executes `ansible.builtin.template` or `ansible.builtin.copy` against `co-axm1-mon`, `de-fsn1-mon`, `co-axm1-db-01`, `de-fsn1-db-01`, or any other managed host
- **THEN** Ansible emits zero `sftp transfer mechanism failed` or `scp transfer mechanism failed` warnings

#### Scenario: Newly provisioned containers boot SFTP-ready
- **WHEN** a new Incus system container is created from `infra/environments/{cube-server,vps-hetzner}/cloud-init/generic.yml.tftpl`
- **THEN** `openssh-sftp-server` is installed, `/etc/ssh/sshd_config` includes `/etc/ssh/sshd_config.d/*.conf`, and `sshd -T` reports an active `subsystem sftp` line on first boot

### Requirement: Drift verification catches broken SFTP subsystems
`roles/base/tasks/verify.yml` SHALL assert in read-only mode that `sshd -T` reports an active `subsystem sftp` directive, failing fast rather than allowing silent fallback to `piped`.

#### Scenario: Missing SFTP server fails verification
- **WHEN** `roles/base` verification runs on a host where `openssh-sftp-server` or `subsystem sftp` is missing
- **THEN** the verification assertion fails with a clear diagnostic message
