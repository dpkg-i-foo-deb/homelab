# Design

## Context

- Current `README.md` is a 3-line placeholder (`234` bytes).
- The actual live architecture is spread across `infra/environments/cube-server/`, `infra/environments/vps-hetzner/`, `ansible/inventory/production/hosts.yaml`, `ansible/playbooks/`, `.woodpecker/`, and 10 living specs in `openspec/specs/`.
- Recent migrations (`ovn-ic-fabric`, `linux-bridge-2-ovn`, `network-cleanup-and-nm-hardening`, `expose-co-axm1-caddy-lan`) retired all legacy Linux bridges, both `transit` networks, both `vpn-gateway` containers, `wg_rescue`, `wg_admin`, and `cube-server/acls/`.
- Note: `de-fsn1` has `dns-hetzner` (`10.0.254.5`) and `monitoring` (`10.0.251.11`) defined in OpenTofu — during implementation, verify `ansible/inventory/production/hosts.yaml` and `ansible/playbooks/` so every depicted service is 100% accurate (e.g., do not label `dns-hetzner` as deployed by `dns.yml` unless confirmed, and mark unstarted services like Grafana accurately if still undeployed).
- Node.js (`node`, `npm`, `npx`) is available in this environment, so Mermaid syntax validation can optionally be checked with a one-off validation check (without adding `package.json` or committed dependencies to the repo).

## Goals / Non-Goals

- **Goals:**
  - Make the repository immediately understandable on GitHub with a polished, concise `README.md` and 4 modular Mermaid diagrams.
  - Ensure diagrams render reliably on both GitHub light and dark themes.
  - Make diagram updates habitual and vendor-neutral via `AGENTS.md` + `openspec/config.yaml` (no heavy CI machinery required).
- **Non-Goals:**
  - External PNG/SVG generation, docs site frameworks (MkDocs/Docusaurus), or root `package.json`/CI bloat.
  - Touching live infra, `.tofu`, `.yml` playbooks, or decrypting Ansible Vault secrets.

## Decisions

### Decision 1: Inline Mermaid in `README.md` (4 focused diagrams, not 1 giant diagram)
- **Choice:** Embed 4 compact `flowchart` diagrams directly inside `README.md`:
  1. **Network & OVN-IC Fabric** (`co-axm1` vs `de-fsn1`, `wg-ovn`, `ovn-uplink`, matching-name `ovn-ic` transit switches, `ovn-ic-peer` point-to-point switches, local peerings).
  2. **Ingress & Split-Horizon DNS Flow** (Home LAN `192.168.8.10:53/80/443`, Public Internet `de-fsn1:80/443`, Blocky DoH upstreams, `dns-lab` → `10.0.5.10`).
  3. **Workloads & Services Topology** (grouped by site and network, showing static container IPs + core apps, distinguishing `ovn-smoke` as temporary test network).
  4. **IaC & CI/CD Delivery Flow** (feature branch → PR → `main` → Woodpecker CI → Ansible + bastion OpenTofu).
- **Why:** GitHub renders Mermaid natively with clean Git diffs and zero external image hosting. Splitting into 4 focused diagrams avoids tiny unreadable text inside GitHub's ~896px README column and lets each diagram stay aligned to its exact change domain (e.g., changing a Caddy forward only touches diagram 2 + the forwards table).
- **GitHub Mermaid safety rules:**
  - Quote every node label containing `()`, `:`, `/`, `[]`, or `→` (e.g., `co_dns_home["dns-home (10.0.2.2)"]`).
  - No HTML tags (`<br/>`, `<b>`, etc.) in labels.
  - Avoid hardcoded light-only/dark-only fills (`style ... fill:#fff`) so GitHub dark mode stays readable; if grouping with `subgraph`, rely on default theme styling.

### Decision 2: Living-documentation contract in `AGENTS.md` + `openspec/config.yaml`
- **Choice:**
  - Add one concise **Architecture Diagrams** rule under `## Change Workflow` (or `## Key Conventions`) in `AGENTS.md`: any change modifying networks, subnets, OVN peerings, `incus_network_forward` entries, hypervisors, containers, deployed services, DNS routing, or CI/CD flows MUST update the affected `README.md` Mermaid diagram(s) and reference tables in the same commit/PR.
  - Uncomment and populate `rules.tasks` and `operations.archive.guidance` in `openspec/config.yaml` with a single-line vendor-neutral reminder (leaving `schema: spec-driven` and `skillsScope: project` untouched).
- **Why:** Ensures both AI coding agents (`AGENTS.md` + OpenSpec) and human contributors follow the exact same rule without adding a fragile custom bot or CI dependency.
- **Alternative rejected:** Auto-generating Mermaid diagrams via a custom Python/HCL parser — high maintenance overhead for a small homelab and worse human readability than curated diagrams.

### Decision 3: Public IP / domain display policy (open question for review)
- **Current repo fact:** `46.224.174.85`, `192.168.8.10`, and `baremetalcloud.org` are already plaintext in `AGENTS.md`, `infra/environments/vps-hetzner/`, `ansible/inventory/production/hosts.yaml`, and `.woodpecker/deploy-site.yml`.
- **Default assumption:** Mirror the same values as `AGENTS.md` unless the user prefers replacing `46.224.174.85` with `<VPS_PUBLIC_IP>` (and/or masking the domain) in `README.md`. Confirm before writing `README.md`.

### Decision 4: Lightweight verification strategy
- **Choice:** During implementation:
  1. Cross-check every CIDR, IP, peer, forward, and container in `README.md` against `infra/environments/`, `ansible/inventory/production/hosts.yaml`, and `ansible/playbooks/`.
  2. Validate all fenced ` ```mermaid ` blocks parse cleanly (either via `npx --yes @mermaid-js/mermaid-cli` to `/tmp` or a quick Node/Mermaid syntax check if network/registry access allows, without installing anything in the repo).
  3. Confirm zero secrets/vault payloads appear and note visual GitHub PR preview verification as the final human check.

## Risks & Mitigations

| Risk | Mitigation |
| --- | --- |
| Diagrams show stale or inaccurate services (e.g., `de-fsn1-mon` / `dns-hetzner` / undeployed Grafana) | Audit `hosts.yaml`, `monitoring.yml`, `dns.yml`, and `infra/environments/` line-by-line before writing `README.md` diagrams. |
| GitHub fails to render a Mermaid block due to unquoted characters | Follow strict quoting rules, avoid HTML tags, and parse-validate blocks / preview on the PR branch before merging. |
| Diagrams drift out of date over time | Codify the update rule in both `AGENTS.md` and `openspec/config.yaml`. |
| Unintended exposure of sensitive info in `README.md` | Never decrypt or paste vault values; confirm public IP handling with user prior to implementation. |
