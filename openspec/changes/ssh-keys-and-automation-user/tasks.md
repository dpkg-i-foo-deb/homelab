## 1. Prerequisites (Operator Key Generation)

- [ ] 1.1 Generate new personal `admin` SSH keypair (separate from GitHub) and commit **only** `admin.pub` to `ansible/playbooks/files/ssh/admin.pub`
- [ ] 1.2 Generate new `bastion` SSH keypair on `co-axm1-bastion` and commit **only** `bastion.pub` to `ansible/playbooks/files/ssh/bastion.pub`
- [ ] 1.3 Confirm out-of-band console/rescue access works on `co-axm1-hv-01` and `de-fsn1-hv-01`

## 2. Phase 1 — Parallel Additive Rollout (`exclusive: false`)

- [ ] 2.1 Update `ansible/playbooks/base.yml` to create the `automation` user across all 22 hosts alongside `ansible`
- [ ] 2.2 Update `ansible/playbooks/base.yml` (`tags: [ssh-keys]`) to authorize `admin.pub` (and `remote_access.pub` if present) on `bmc`, and `bastion.pub` + `woodpecker-deploy-key.pub` on `automation` (`exclusive: false`)
- [ ] 2.3 Run `base.yml --tags ssh-keys` from `bastion` and verify connectivity as `bmc` (with `admin` key) and `automation` (with `bastion` key) across all 22 hosts

## 3. Phase 2 — Cutover Config & CI Pipelines

- [ ] 3.1 Update `ansible/inventory/production/` and `ansible.cfg` to connect as `automation` using the dedicated `bastion` private key
- [ ] 3.2 Update all 9 `.woodpecker/` pipelines to connect as `automation` using `$SSH_PRIVATE_KEY` and verify a CI run passes
- [ ] 3.3 Update `infra/environments/cube-server/cloud-init/generic.yml.tftpl` and `infra/environments/vps-hetzner/cloud-init/generic.yml.tftpl` to provision `automation` instead of `ansible`

## 4. Phase 3 — Prune Undeclared Keys & Retire `ansible`

- [ ] 4.1 Enable `exclusive: true` in `ansible/playbooks/base.yml` using a **single** newline-joined `key:` call per user (`bmc` and `automation`) and add read-only verification assertions confirming no stray keys remain
- [ ] 4.2 Verify personal `bmc` access (including both hypervisors), `bastion` `automation` access, and Woodpecker CI access still succeed
- [ ] 4.3 Remove the legacy `ansible` user across all 22 hosts and verify `ansible` cannot log in

## 5. Follow-up

- [ ] 5.1 Resume `feat/termix-dynamic-hosts-config` (`remote_access` key) once this change is merged
