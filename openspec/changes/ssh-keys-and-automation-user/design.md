## Context

Currently:
- `cloud-init/generic.yml.tftpl` (both sites) creates `bmc` and `ansible`, authorizing OpenTofu variables `ssh_public_key` and `ssh_automation_key` (stored only in `.tfvars` on `bastion`, not in Ansible) on **both** users.
- `ansible/playbooks/base.yml` (`tags: [ssh-keys]`) pushes `ansible/playbooks/files/woodpecker/woodpecker-deploy-key.pub` to `{{ ansible_user }}` (`ansible`) with `exclusive: false`.
- All 9 `.woodpecker/` pipelines write `$SSH_PRIVATE_KEY` to `~/.ssh/id_rsa` and pass `--private-key ~/.ssh/id_rsa`.
- Hypervisors (`co-axm1-hv-01`, `de-fsn1-hv-01`) are outside `cloud-init/generic.yml.tftpl`, so their `authorized_keys` are not tracked in IaC.
- `99-homelab.conf` already sets `PermitRootLogin no`, `PasswordAuthentication no`, and `KbdInteractiveAuthentication no`.

## Goals / Non-Goals

**Goals:**
- Zero lockout during migration (parallel `automation` user alongside `ansible`, verified before pruning or deleting `ansible`).
- Tool-agnostic `automation` account replacing `ansible` across all 22 hosts.
- Strict separation of duties via 4 dedicated SSH keys (public keys only in git).
- Single source of truth in `ansible/playbooks/base.yml` with `exclusive: true` enabled only after verification, automatically pruning every stray/undeclared key (including the operator's old GitHub-reused key).

**Non-Goals:**
- Removing passwordless `sudo` (tracked separately in `openspec/ROADMAP.md`).
- Rotating the Woodpecker CI key (`woodpecker-deploy-key.pub` is explicitly reused).
- Enabling SSH login for `root` (`PermitRootLogin no` stays enforced).
- Applying `termix-dynamic-hosts-config` (resumes on `feat/termix-dynamic-hosts-config` after this change lands).

## Target Key-to-User Matrix

| Public Key (committed in repo) | Private Key Owner / Location | Authorized Users | Target Hosts |
|---|---|---|---|
| `ansible/playbooks/files/ssh/admin.pub` *(new, separate from GitHub)* | Operator workstation | `bmc` only | All 22 hosts |
| `ansible/playbooks/files/ssh/bastion.pub` *(new)* | `bastion` (`co-axm1-bastion`) | `automation` only | All 22 hosts |
| `ansible/playbooks/files/woodpecker/woodpecker-deploy-key.pub` *(reused)* | Woodpecker CI secret `$SSH_PRIVATE_KEY` | `automation` only | All 22 hosts |
| `remote_access.pub` *(generated on `de-fsn1-remote`, read via `delegate_to`)* | `de-fsn1-remote` (`/home/bmc/.config/termix/remote_access`) | `bmc` only | All 22 hosts |

> Note: `remote_access.pub` is optional in `base.yml` (`when: stat.exists`) until `termix-dynamic-hosts-config` lands; once present, it is included in `bmc`'s `authorized_keys` list so `exclusive: true` never prunes it!

## Parallel Migration Sequence (Zero Lockout)

1. **Prerequisites (operator generates and validates each key off-repo):**
   - Generate new personal `admin` keypair (`~/.ssh/homelab_admin`, separate from GitHub), verify fingerprint with `ssh-keygen -lf`, and commit **only** `admin.pub` to `ansible/playbooks/files/ssh/admin.pub`.
   - Generate new `bastion` keypair on `co-axm1-bastion` (`~/.ssh/homelab_bastion`), verify fingerprint with `ssh-keygen -lf`, and commit **only** `bastion.pub` to `ansible/playbooks/files/ssh/bastion.pub`.
   - Validate the reused `ansible/playbooks/files/woodpecker/woodpecker-deploy-key.pub` fingerprint matches Woodpecker CI secret `SSH_PRIVATE_KEY`.
   - Note that `remote_access` is generated idempotently on `de-fsn1-remote` when `feat/termix-dynamic-hosts-config` resumes.
   - Confirm direct out-of-band hypervisor console/rescue access is available on `co-axm1-hv-01` and `de-fsn1-hv-01`.
2. **Phase 1 — Additive rollout (`exclusive: false`):**
   - Commit `admin.pub` and `bastion.pub` to `ansible/playbooks/files/ssh/`.
   - In `base.yml`, ensure user `automation` exists (matching `ansible`'s groups and temporary `sudo` rules) across all 22 hosts.
   - Authorize `admin.pub` (and `remote_access.pub` if present) on `bmc`, and `bastion.pub` + `woodpecker-deploy-key.pub` on `automation` (keeping `exclusive: false` and keeping `ansible` untouched).
3. **Phase 2 — Live verification before cutover:**
   - Verify operator SSH login as `bmc` using `admin` key on both hypervisors and containers.
   - Verify `bastion` SSH login as `automation` using `bastion` key across all 22 hosts.
   - Verify Woodpecker CI connects as `automation` using `$SSH_PRIVATE_KEY`.
4. **Phase 3 — Cutover config & pipelines:**
   - Switch `ansible/inventory/production/` / `ansible.cfg` to `automation` with explicit `bastion` private key path.
   - Update all 9 `.woodpecker/` pipelines to connect as `automation`.
   - Update both `cloud-init/generic.yml.tftpl` templates to create `automation` instead of `ansible` (and use the declared public keys).
5. **Phase 4 — Prune stray keys & remove `ansible`:**
   - Flip `exclusive: true` in `base.yml` for `bmc` and `automation` (passing the **complete** list of keys for each user in a single `key:` newline-joined string so `exclusive: true` doesn't fight across tasks!).
   - Verify old GitHub-reused key and old `ssh_automation_key` are gone from `bmc` and `automation`.
   - Remove the legacy `ansible` user last, after confirming all 22 hosts are reachable via `bmc` and `automation`.

## Risks / Trade-offs

- **Important `ansible.posix.authorized_key` pitfall:** Running two separate `authorized_key` tasks with `exclusive: true` on the same user causes the second task to wipe the first task's key! Each user (`bmc`, `automation`) MUST receive all of its allowed keys joined in a **single** `authorized_key` call when `exclusive: true` is enabled.
- **Hypervisor access safety:** Direct host access (`192.168.8.10`, Hetzner public IP) must be verified with the new `admin` key *before* enabling `exclusive: true`.
- **Single-source consistency:** Because `remote_access.pub` is generated on `de-fsn1-remote` (not committed), `base.yml` must always read it when `exclusive: true` runs on `bmc` — otherwise `exclusive: true` would prune Termix's key. Assert `de-fsn1-remote` is reachable and handle `stat` explicitly (fail closed rather than silently pruning `remote_access.pub` once Termix is enabled).
