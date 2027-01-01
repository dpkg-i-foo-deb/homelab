## 1. Prerequisites — Key Generation & Validation (Step by Step)

- [ ] 1.1 **Generate personal `admin` keypair** (on operator workstation, separate from GitHub):
  - Run: `ssh-keygen -t ed25519 -a 100 -C "admin@homelab" -f ~/.ssh/homelab_admin` *(use a strong passphrase — never empty)*
  - Validate permissions: `chmod 700 ~/.ssh && chmod 600 ~/.ssh/homelab_admin && chmod 644 ~/.ssh/homelab_admin.pub`
  - Verify public key format & fingerprint: `ssh-keygen -lf ~/.ssh/homelab_admin.pub`
  - Commit **only** the public key to `ansible/playbooks/files/ssh/admin.pub` (never commit `~/.ssh/homelab_admin`).
- [ ] 1.2 **Generate `bastion` automation keypair** (on `co-axm1-bastion` as user `bmc`):
  - Run: `ssh-keygen -t ed25519 -a 100 -C "bastion-automation@homelab" -f ~/.ssh/homelab_bastion` *(passphrase + `ssh-agent` recommended; use `-N ""` only if unattended runs require it)*
  - Validate permissions: `chmod 700 ~/.ssh && chmod 600 ~/.ssh/homelab_bastion && chmod 644 ~/.ssh/homelab_bastion.pub`
  - Verify public key fingerprint: `ssh-keygen -lf ~/.ssh/homelab_bastion.pub`
  - Commit **only** the public key to `ansible/playbooks/files/ssh/bastion.pub` (never commit `~/.ssh/homelab_bastion`).
- [ ] 1.3 **Validate reused Woodpecker CI/CD keypair** (no regeneration needed):
  - Verify `ansible/playbooks/files/woodpecker/woodpecker-deploy-key.pub` exists and check its fingerprint: `ssh-keygen -lf ansible/playbooks/files/woodpecker/woodpecker-deploy-key.pub`
  - Confirm matching private key is stored in Woodpecker CI secret `SSH_PRIVATE_KEY`.
- [ ] 1.4 **Note on `remote_access` keypair (Termix)**:
  - Generated idempotently on `de-fsn1-remote` (`/home/bmc/.config/termix/remote_access`) when `feat/termix-dynamic-hosts-config` resumes after this change lands; `base.yml` checks its existence before adding it to `bmc`'s key list.
- [ ] 1.5 **Confirm out-of-band hypervisor recovery access**:
  - Verify direct console/rescue access works on `co-axm1-hv-01` and `de-fsn1-hv-01` before modifying `authorized_keys`.

## 2. Phase 1 — Parallel Additive Rollout (`exclusive: false`)

- [x] 2.1 Update `ansible/playbooks/base.yml` to create the `automation` user across all 22 hosts alongside `ansible` (matching groups and temporary sudo rules)
- [x] 2.2 Update `ansible/playbooks/base.yml` (`tags: [ssh-keys]`) to authorize `admin.pub` (and `remote_access.pub` if present) on `bmc`, and `bastion.pub` + `woodpecker-deploy-key.pub` on `automation` (`exclusive: false`)
- [ ] 2.3 Run `ansible-playbook ansible/playbooks/base.yml --tags ssh-keys` from `bastion` (keeping current `ansible` user/key)
- [ ] 2.4 Validate new access across all 22 hosts **before** any cutover:
  - Test `bmc` login with `~/.ssh/homelab_admin` on both hypervisors and a container at each site (`co-axm1`, `de-fsn1`)
  - Test `automation` login with `~/.ssh/homelab_bastion` across all 22 hosts (`ansible all -u automation --private-key ~/.ssh/homelab_bastion -m ping`)

## 3. Phase 2 — Cutover Config & CI Pipelines

- [ ] 3.1 Update `ansible/inventory/production/` and `ansible.cfg` to connect as `automation` using `~/.ssh/homelab_bastion` and validate with `ansible all -m ping`
- [ ] 3.2 Update all 9 `.woodpecker/` pipelines to connect as `automation` using `$SSH_PRIVATE_KEY` and validate with a real CI run
- [ ] 3.3 Update `infra/environments/cube-server/cloud-init/generic.yml.tftpl` and `infra/environments/vps-hetzner/cloud-init/generic.yml.tftpl` to provision `automation` instead of `ansible` and validate with `tofu validate` on both environments

## 4. Phase 3 — Prune Undeclared Keys & Retire `ansible`

- [ ] 4.1 Enable `exclusive: true` in `ansible/playbooks/base.yml` using a **single** newline-joined `key:` call per user (`bmc` and `automation`) and add read-only `post_tasks:` assertions verifying no stray keys remain
- [ ] 4.2 Run `ansible-playbook ansible/playbooks/base.yml --tags ssh-keys` and validate:
  - Personal `bmc` SSH works with `~/.ssh/homelab_admin` (including both hypervisors)
  - Old GitHub-reused key is rejected for `bmc` and `automation`
  - `bastion` `automation` SSH works with `~/.ssh/homelab_bastion`
  - Woodpecker CI connects as `automation` with `$SSH_PRIVATE_KEY`
- [ ] 4.3 Remove the legacy `ansible` user across all 22 hosts and validate `ansible` login is rejected

## 5. Follow-up

- [ ] 5.1 Resume `feat/termix-dynamic-hosts-config` (`remote_access` key) once this change is merged
