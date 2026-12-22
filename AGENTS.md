# AGENTS.md

Lean, vendor-neutral context for AI coding agents working in this homelab repository.

## Overview
Hybrid homelab Infrastructure-as-Code split across two independent **Incus** deployments:
- **`cube-server`** (`192.168.8.10`, Incus remote `cube`, subnets `10.0.0.0/21` / `10.0.x.0/24`) — local workloads.
- **`vps-hetzner`** (`46.224.174.85`, Incus remote `hetzner-vps`, subnets `10.0.251.0/22` / `10.0.25x.0/24`) — public-facing and cloud workloads.

## Repository Layout
- `infra/environments/cube-server/` — OpenTofu (`.tofu`) config for local Incus networks, ACLs, storage, cloud-init, and system containers.
- `infra/environments/vps-hetzner/` — OpenTofu config for the VPS Incus deployment.
- `ansible/` — Playbooks (`ansible/playbooks/site.yml` + per-stack playbooks), templates, inventory (`ansible/inventory/production/hosts.yaml`), roles, and vendored collections.
- `.woodpecker/` — Woodpecker CI/CD pipelines.
- `scripts/` — Standalone helper scripts.

## Critical Safety Rules
1. **Work on feature branches, never push unverified changes to `main`.** Woodpecker auto-deploys from `main` (e.g., `.woodpecker/deploy-site.yml` runs on push to `main` and daily at `03:00`).
2. **Never break out-of-band hypervisor access.** Keep direct host access (`192.168.8.10` / Hetzner public IP) independent of overlay networks, VPNs, or reverse-proxy changes.
3. **Prefer zero-reinstall, parallel migrations.** When changing networks or core services, stand up the new stack alongside existing bridges/services and migrate one low-risk container at a time.
4. **Never commit plaintext secrets or unencrypted vault files.** Keep credentials in Ansible Vault / environment variables / CI secrets.
5. **Do not modify unrelated dirty files** without asking (check `git status` first).

## Key Conventions
- **Ansible**: `ansible.cfg` configures `inventory = ansible/inventory`, `roles_path = ansible/roles:./`, and `collections_path = ansible/ansible_collections:./:/usr/share/ansible/collections`. Collections are listed in `requirements.yml`.
- **OpenTofu**: Uses `lxc/incus` provider (`version = "1.0.2"`). Keep `cube-server` and `vps-hetzner` subnets non-overlapping. State lives on the bastion host (not accessible from `code-server`), so skip `tofu plan`/`apply` here.
- **Networking**: When stacking OVN (Geneve) over WireGuard, account for encapsulation overhead (MTU ~1360 or lower) before migrating workloads.
- **Linting**: Let `.ansible-lint` (`profile: production`, `strict: true`) enforce Ansible style rules rather than duplicating style checklists here.

## Validation Commands
Run only the checks relevant to what you changed (do not apply live infra changes without explicit approval):
```bash
# Ansible
ansible-lint ansible/playbooks/
ansible-playbook --syntax-check ansible/playbooks/site.yml
ansible-playbook --check --diff ansible/playbooks/<playbook>.yml

# OpenTofu (syntax/schema only — state lives on bastion, so run plan/apply there)
tofu -chdir=infra/environments/cube-server validate
tofu -chdir=infra/environments/vps-hetzner validate
```

## Change Workflow
For multi-step architectural changes (e.g., migrations, networking redesigns), plan first in plain Markdown specs (e.g., `openspec/`) before editing production configs or playbooks.
