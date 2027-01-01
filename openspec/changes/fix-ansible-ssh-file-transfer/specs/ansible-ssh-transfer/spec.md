## ADDED Requirements

### Requirement: Managed hosts support warning-free Ansible SFTP file transfers
Every managed Debian host (`all:!hypervisors`, and hypervisors where applicable) SHALL have `openssh-sftp-server` installed, an active `Subsystem sftp` configuration in OpenSSH, and clean non-interactive SSH output so Ansible transfers files via `sftp` without falling back to `scp` or `piped`.

#### Scenario: Template and copy tasks complete with zero transfer warnings
- **WHEN** an Ansible playbook executes `ansible.builtin.template` or `ansible.builtin.copy` against `co-axm1-mon`, `de-fsn1-mon`, `co-axm1-db-01`, `de-fsn1-db-01`, or any other managed host
- **THEN** Ansible emits zero `sftp transfer mechanism failed` or `scp transfer mechanism failed` warnings

#### Scenario: Newly provisioned containers boot SFTP-ready
- **WHEN** a new Incus system container is created from `infra/environments/{cube-server,vps-hetzner}/cloud-init/generic.yml.tftpl`
- **THEN** `openssh-sftp-server` is installed and `sshd -T` reports an active `subsystem sftp` line on first boot

### Requirement: Drift verification catches broken SFTP subsystems
`roles/base/tasks/verify.yml` SHALL assert in read-only mode that `openssh-sftp-server` is present and the SFTP subsystem binary exists and is executable, failing fast rather than allowing silent fallback to `piped`.

#### Scenario: Missing SFTP server fails verification
- **WHEN** `roles/base` verification runs on a host where `openssh-sftp-server` or `/usr/lib/openssh/sftp-server` is missing
- **THEN** the verification assertion fails with a clear diagnostic message
