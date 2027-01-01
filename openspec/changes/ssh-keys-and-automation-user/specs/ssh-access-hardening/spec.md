## ADDED Requirements

### Requirement: Tool-Agnostic `automation` Account
All 22 managed hosts (both hypervisors and 20 system containers) SHALL provide a tool-agnostic `automation` user replacing the legacy `ansible` user for IaC and CI/CD runs.

#### Scenario: Parallel creation before cutover
- **WHEN** Phase 1 of `ansible/playbooks/base.yml` executes
- **THEN** `automation` exists on all 22 hosts alongside `ansible` with required groups and sudo privileges until cutover verification completes

#### Scenario: Legacy `ansible` user retired last
- **WHEN** `bastion`, Woodpecker CI, and OpenTofu `cloud-init` templates have been verified on `automation`
- **THEN** the legacy `ansible` user is removed from all 22 hosts

### Requirement: Four-Key Least-Privilege SSH Access with Pruning
`ansible/playbooks/base.yml` (`tags: [ssh-keys]`) SHALL be the sole authority for fleet `authorized_keys`, enforcing the exact 4-key separation matrix and pruning all undeclared keys (`exclusive: true`) once verified.

#### Scenario: Strict separation between `bmc` and `automation`
- **WHEN** `base.yml` applies the complete key list per user in a single `ansible.posix.authorized_key` call with `exclusive: true`
- **THEN** `bmc` authorizes **only** `admin.pub` (separate from GitHub) and `remote_access.pub` (when enabled)
- **AND** `automation` authorizes **only** `bastion.pub` and `woodpecker-deploy-key.pub`
- **AND** `PermitRootLogin no` remains enforced on all hosts
- **AND** no undeclared SSH key (including the operator's GitHub key) remains in `authorized_keys` for `bmc` or `automation`

#### Scenario: Zero private keys committed
- **WHEN** repository files are audited
- **THEN** only public `.pub` keys are committed under `ansible/playbooks/files/ssh/` and `ansible/playbooks/files/woodpecker/`
- **AND** zero private SSH key material is present in git
