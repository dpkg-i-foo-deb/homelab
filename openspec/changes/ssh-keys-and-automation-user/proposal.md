## Why

SSH access across the homelab currently relies on mixed, partially undeclared keys:
- `ssh_public_key` and `ssh_automation_key` live only in OpenTofu `.tfvars` on `bastion` and are not tracked in Ansible.
- The operator's personal SSH key is reused with GitHub.
- Hypervisors (`co-axm1-hv-01`, `de-fsn1-hv-01`) are provisioned outside `cloud-init/generic.yml.tftpl`, so their `authorized_keys` are not declared in IaC.
- Automation uses a tool-named `ansible` user instead of a tool-agnostic `automation` account.
- Because not all valid keys are declared in `ansible/playbooks/base.yml`, enabling `exclusive: true` to prune stray keys would lock out personal SSH, automation, and direct hypervisor access.

This change is a prerequisite for `termix-dynamic-hosts-config` (on hold on `feat/termix-dynamic-hosts-config`).

## What Changes

- **Zero-lockout parallel user migration (`ansible` → `automation`)**:
  - Stand up a tool-agnostic `automation` user alongside `ansible` across all 22 managed hosts (both hypervisors and 20 system containers).
  - Keep `PermitRootLogin no` everywhere (no SSH key access to `root`).
- **4-key least-privilege separation** (only public `.pub` keys committed under `ansible/playbooks/files/ssh/`; zero private keys in git):
  - `admin.pub` *(new personal key, separate from GitHub)* → `bmc` only.
  - `bastion.pub` *(new key generated on/for `bastion`)* → `automation` only (plus `ansible` temporarily during cutover).
  - `woodpecker-deploy-key.pub` *(reused from `ansible/playbooks/files/woodpecker/woodpecker-deploy-key.pub`)* → `automation` only (plus `ansible` temporarily during cutover).
  - `remote_access.pub` *(generated on `de-fsn1-remote` by `remote.yml` when Termix change resumes)* → `bmc` only.
- **Single central SSH key authority (`ansible/playbooks/base.yml`)**:
  - Consolidate all fleet `authorized_keys` management in `base.yml` (`tags: [ssh-keys]`), covering `bmc`, `automation` (and temporary `ansible` during migration).
  - Flip `exclusive: true` **only after** parallel verification confirms every host accepts the new keys via `bmc` and `automation`.
- **Cutover & cleanup**:
  - Update OpenTofu `cloud-init/generic.yml.tftpl` templates (`cube-server`, `vps-hetzner`) to provision `automation` with the declared keys instead of `ansible`.
  - Update `ansible/inventory/production/` and `ansible.cfg` to connect as `automation`.
  - Update all 9 `.woodpecker/` pipelines to connect as `automation` using `$SSH_PRIVATE_KEY`.
  - Remove the legacy `ansible` user **last**, after verifying `bastion`, Woodpecker, and personal `bmc` access across all 22 hosts.
- **Out of scope**:
  - Removing passwordless `sudo` (tracked separately in `openspec/ROADMAP.md`).
  - Termix dynamic hosts config (`feat/termix-dynamic-hosts-config`, on hold).

## Capabilities

### New Capabilities
- `ssh-access-hardening`: Declarative, zero-drift, least-privilege SSH key management across all 22 hosts with a tool-agnostic `automation` account and automatic pruning (`exclusive: true`) of undeclared keys.

## Impact

- **Ansible**: `ansible/playbooks/base.yml` (centralized `ssh-keys` & `automation` user), `ansible/playbooks/files/ssh/` (new `.pub` keys only), `ansible.cfg`, and `ansible/inventory/production/`.
- **OpenTofu**: `infra/environments/cube-server/cloud-init/generic.yml.tftpl`, `infra/environments/vps-hetzner/cloud-init/generic.yml.tftpl` (future container builds).
- **CI/CD**: All 9 pipelines in `.woodpecker/` (`deploy-*.yaml`, `deploy-site.yml`, `base-config.yaml`, `build-images.yaml`).
- **No network/port/firewall/DNS topology changes**: All hosts, subnets, peerings, and endpoints remain unchanged.
