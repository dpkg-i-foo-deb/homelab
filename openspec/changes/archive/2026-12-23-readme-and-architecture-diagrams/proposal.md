# Proposal

## Why

[README.md](../../../README.md) is currently a 3-line placeholder written before the hybrid `co-axm1` ↔ `de-fsn1` OVN/OVN-IC migration. Visitors, future operators, and AI agents browsing the repository on GitHub have no clear overview or visual diagram of the sites, networks, OVN-IC transit switches, chained ingress forwards, split-horizon DNS, deployed services, or CI/CD automation.

Without a documented maintenance rule tying architecture changes to `README.md` updates, diagrams also drift rapidly from the live Infrastructure-as-Code state.

## What Changes

- **Overhaul root `README.md`** into a clean, scannable, GitHub-native landing page grounded exclusively in repository-verified facts (zero plaintext secrets or decrypted vault values):
  - Project overview, architecture-at-a-glance summary table (`co-axm1` and `de-fsn1`), and quick navigation links (`AGENTS.md`, `openspec/ROADMAP.md`, `openspec/specs/`).
  - **Four focused, GitHub-rendered Mermaid diagrams** (sized for readable rendering on GitHub light and dark themes rather than one cramped graph):
    1. **Multi-Site Network & OVN-IC Fabric** — hypervisors, `wg-ovn` underlay (`10.250.0.0/24`, MTU `1420`, Geneve MTU `1360`), `ovn-uplink` bridges, all OVN workload networks, matching-name `ovn-ic` transit switches, and point-to-point `ovn-ic-peer` transit switches.
    2. **Ingress & Split-Horizon DNS Flow** — home LAN (`192.168.8.0/24` + GL.iNet router) chained forwards (`192.168.8.10:53/80/443`), public internet chained forwards (`de-fsn1-hv-01:80/443`), Blocky DoH upstreams (`1.1.1.1`, `8.8.8.8`), and internal `dns-lab` (`10.0.2.5`) → `10.0.5.10` split-horizon resolution.
    3. **Workloads & Services Topology** — all active system containers across `co-axm1` and `de-fsn1` with their hosted apps and static IPs.
    4. **IaC & CI/CD Workflow** — feature branch → PR → `main` → Woodpecker CI (`.woodpecker/`) → Ansible + bastion-managed OpenTofu (`lxc/incus`).
  - **Compact reference tables** (networks & CIDRs, container/service inventory, ingress forwards) plus repository layout and validation commands.
- **Keep diagrams living & accurate on every architectural change:**
  - Add a concise rule to `AGENTS.md` requiring any PR/commit that modifies networks, subnets, OVN peerings, `incus_network_forward` rules, hypervisors, containers, deployed services, DNS routing, or CI/CD flows to update the affected Mermaid diagram(s) and tables in `README.md` in the same change.
  - Add an advisory guidance entry in `openspec/config.yaml` (`rules.tasks` / `operations.archive.guidance`) reminding future OpenSpec changes to include `README.md` diagram/table updates when architecture changes.

### Out of Scope

- Hosting external diagram images (PNG/SVG assets committed to git) — native Mermaid blocks in `README.md` diff cleanly in Git and render directly on GitHub.
- Adding heavy CI pipelines or npm packages to the repo root solely for documentation linting (optional lightweight `npx` check during implementation only if helpful; see `design.md`).
- Decrypting or publishing Ansible Vault values, credentials, private keys, or internal tokens.
- Modifying any OpenTofu (`.tofu`), Ansible (`.yml`/`.j2`), or Woodpecker (`.woodpecker/`) production configuration.
- Reorganizing existing `openspec/specs/` or updating unrelated stale docs (e.g., `AGENTS.md` line 11 still mentions `ACLs` under `cube-server/` — note separately if desired).

## Capabilities

### New Capabilities
- `repo-documentation-and-diagrams`: Defines the required structure, accuracy, GitHub-safe Mermaid formatting, security hygiene, and living-update contract for `README.md`, `AGENTS.md`, and `openspec/config.yaml`.

### Modified Capabilities
- *(None — no existing spec covers repository documentation or architecture diagrams.)*

## Impact

- **Files planned to change (during implementation, not this proposal):** `README.md`, `AGENTS.md`, `openspec/config.yaml`.
- **Zero runtime/infrastructure impact:** No live hypervisor, container, OpenTofu, or Ansible changes.
- **Open review question:** Confirm whether the public VPS IP (`46.224.174.85`) and `baremetalcloud.org` domain (already plaintext in `AGENTS.md`, `infra/`, and `.woodpecker/`) should appear verbatim in `README.md` or use placeholders (e.g., `<VPS_PUBLIC_IP>`).
