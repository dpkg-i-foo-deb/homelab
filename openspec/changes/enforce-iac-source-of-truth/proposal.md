# Proposal: Enforce IaC as the Single Source of Truth

## Why

During recent work on `co-axm1-bastion` (stale runtime `resolvectl` DNS override `1.1.1.1 8.8.8.8` hiding the valid `10.0.2.5` OVN DHCP lease) and the Garage cluster bootstrap (where manual `garage node connect` / `layout assign` / `bucket create` commands were proposed before moving to the declarative Admin API v1 in Ansible), ad-hoc manual commands introduced drift risk and bypassed the repository as the authoritative state.

The repository needs an explicit, enforced rule at the **architecture and agent-instruction level** so every AI agent and operator consistently treats OpenTofu and Ansible as the sole configuration path and reserves manual commands strictly for running playbooks, applying OpenTofu, and read-only troubleshooting.

## What Changes

- **Add a new Architecture Constraint in `AGENTS.md`:**
  - **IaC as Single Source of Truth (Zero Drift):** All infrastructure, OS, network, container, service, and cluster configuration MUST be declared in **OpenTofu** or **Ansible** whenever a declarative provider, module, or API exists (preferring native modules/APIs such as `ansible.builtin.uri` over CLI wrappers).
  - **Allowed manual commands (strictly limited):**
    1. Executing Ansible playbooks (`ansible-playbook`, `ansible-lint`).
    2. Executing OpenTofu workflows (`tofu plan`, `tofu apply`, `tofu validate`).
    3. Read-only troubleshooting and diagnostics (`incus exec ...`, `journalctl`, `dig`, `curl`, `resolvectl status`, `df -h`).
  - **No persistent manual mutations:** Never propose manual state-mutating commands (e.g., `garage node connect`, `garage layout assign`, `resolvectl dns`, `incus config set`, editing files on live hosts) as the solution — if a one-off emergency recovery is strictly unavoidable, it must be immediately followed by codifying the fix and a drift-catching assertion (`tasks/verify.yml` / `post_tasks:`) in the same change.
- **Reinforce the same constraint in `openspec/config.yaml`** under `context:` and `rules.tasks:` so every future OpenSpec proposal, design, and task list enforces IaC-first implementation and flags any unavoidable manual step as an explicit bootstrap gap with a follow-up automation task.
- **Add a brief `README.md` reference note** (non-diagram text note, no topology change) documenting the repository's zero-drift IaC policy.
- **Add a living specification** (`openspec/specs/iac-source-of-truth/spec.md`) codifying the rule and acceptance scenarios.

## Capabilities

### New Capabilities
- `iac-source-of-truth`: Repository-wide architecture rule requiring all persistent configuration to live in OpenTofu/Ansible with zero live drift, restricting manual commands exclusively to running playbooks, applying OpenTofu, and troubleshooting.

## Impact

- **Files to update on apply:** `AGENTS.md`, `openspec/config.yaml`, `README.md` (short policy note only — no Mermaid diagram changes needed).
- **No live infrastructure changes, no OpenTofu applies, no playbook runs required.**
- **Zero conflict** with existing rules (complements *Role-Owned Ansible Implementations*, *Ansible Verification Convention*, *Reusable Helper Scripts*, and *Critical Safety Rules*).
