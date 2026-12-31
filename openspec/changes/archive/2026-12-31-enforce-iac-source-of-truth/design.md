# Design: Enforce IaC as the Single Source of Truth

## 1. Placement & Minimalism

To prevent rule sprawl and keep `AGENTS.md` lean and scannable, the rule belongs in three exact places (each concise, vendor-neutral, and mutually consistent):

1. **`AGENTS.md` (`## Architecture Constraints`):**
   Add one crisp bullet titled **`IaC as single source of truth (zero drift).`** covering:
   - All persistent config (infra, OS, network, container, service, cluster bootstrap/layout/buckets/roles) MUST live in OpenTofu (`infra/`) or Ansible (`ansible/`), following best practices and preferring native providers/modules/APIs (`ansible.builtin.uri`, `systemd_service`, etc.).
   - Manual commands given to the operator are strictly limited to:
     - running Ansible playbooks / checks (`ansible-playbook`, `ansible-lint`),
     - running OpenTofu workflows (`tofu validate`/`plan`/`apply`),
     - troubleshooting / read-only diagnostics.
   - Never substitute imperative manual mutation commands for IaC. If an emergency recovery command is unavoidable during troubleshooting, immediately follow it in the same change with the IaC fix or a read-only drift assertion (`tasks/verify.yml` / `post_tasks:`).
2. **`openspec/config.yaml` (`context:` + `rules.tasks:`):**
   - Append the concise IaC-first / zero-drift constraint to `context:`.
   - Add a `rules.tasks:` entry ensuring OpenSpec task lists never prescribe manual mutation commands when Ansible/OpenTofu can own the state (and explicitly mark any truly impossible bootstrap step with a follow-up automation task).
3. **`README.md`:**
   - Add a single concise bullet under the architecture/principles section (no diagram changes required since no network, container, or service topology changes).

## 2. Recent Evidence Grounding This Rule

- **Garage cluster bootstrap (`ha-distributed-datastore`):** Initially suggested manual `garage node connect` / `layout assign` / `bucket create` commands; replaced cleanly with idempotent declarative `ansible.builtin.uri` tasks against Garage Admin API v1 driven by `host_vars` and `group_vars` (`d6f72e3`).
- **`co-axm1-bastion` DNS drift:** Stale runtime `resolvectl` override (`1.1.1.1 8.8.8.8`) silently bypassed the `10.0.2.5` OVN DHCP lease; resolved by reverting runtime state **and** adding a read-only `resolvectl dns eth0` drift assertion in `roles/base/tasks/verify.yml` (`a409761`).

## 3. Compatibility & Non-Goals

- Does **not** ban short one-off read-only diagnostic commands in chat (explicitly allowed).
- Does **not** forbid emergency OOB recovery when access is broken — it only requires codifying prevention/verification in IaC immediately afterward.
- Does **not** touch `scripts/` rules (`scripts/` remains strictly for agent-internal reusable helpers).
