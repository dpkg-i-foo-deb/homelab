# Tasks

> **Safety reminder:** Documentation-only change — do not touch live hypervisors, containers, `.tofu` files, Ansible playbooks, or decrypt any Ansible Vault secrets.

## 0. Source-of-Truth Verification & Decisions

- [x] 0.1 Confirm with user whether `README.md` should display `46.224.174.85` literally (matching `AGENTS.md` and `infra/`) or use a placeholder such as `<VPS_PUBLIC_IP>`. *(Confirmed `2026-12-23`: use actual IP addresses.)*
- [x] 0.2 Inspect `ansible/inventory/production/hosts.yaml`, `ansible/playbooks/{monitoring,dns,registry,streaming,code,automation,remote,security,knowledge,vpn,torrent,reverse_proxy}.yml`, and `infra/environments/` to verify every active container's exact hosted services (especially `de-fsn1-mon`, `dns-hetzner`, `co-axm1-mon`, and `co-axm1-proxy` / `de-fsn1-proxy` Caddy site lists) and note any currently undeployed services clearly.

## 1. Author `README.md` & Mermaid Diagrams

- [x] 1.1 Replace the placeholder `README.md` with a polished, GitHub-native overview covering title/summary, architecture-at-a-glance table (`co-axm1` and `de-fsn1`), and quick links to `AGENTS.md`, `openspec/ROADMAP.md`, and `openspec/specs/`.
- [x] 1.2 Add **Diagram 1 — Multi-Site Network & OVN-IC Fabric** (`flowchart`) showing `co-axm1`, `de-fsn1`, `wg-ovn` (`10.250.0.0/24`, MTU `1420`, Geneve MTU `1360`), `ovn-uplink` bridges, all OVN workload networks, matching-name `ovn-ic` transit switches, `ovn-ic-peer` point-to-point transit switches, and same-site local peerings (omitting retired `transit`/`vpn-gateway`/legacy bridges).
- [x] 1.3 Add **Diagram 2 — Ingress & Split-Horizon DNS Flow** (`flowchart`) showing home LAN (`192.168.8.0/24` + GL.iNet `192.168.8.1`) → `192.168.8.10:53/80/443`, public internet → `de-fsn1-hv-01:80/443`, chained `incus_network_forward` targets (`10.240.0.240`, `10.240.0.242`, `10.241.0.240`), Blocky literal-IP DoH upstreams (`1.1.1.1`, `8.8.8.8`), and `dns-lab` (`10.0.2.5`) → `10.0.5.10`.
- [x] 1.4 Add **Diagram 3 — Workloads & Services Topology** (`flowchart`) grouping all active system containers and hosted services across both sites with static IPs (clearly labeling `ovn-smoke` / `ovn-test-*` as temporary if still present).
- [x] 1.5 Add **Diagram 4 — IaC & CI/CD Delivery Workflow** (`flowchart`) covering feature branches → PR → `main` → Woodpecker CI (`.woodpecker/*.yml` + daily `03:00` cron) → Ansible + bastion-managed OpenTofu (`lxc/incus`).
- [x] 1.6 Add compact reference tables (networks & CIDRs, container/service inventory, active `incus_network_forward` rules), repository layout tree, OpenSpec/safety highlights, validation commands, and license link.

## 2. Codify Living-Documentation Maintenance Rule

- [x] 2.1 Update `AGENTS.md` with a concise rule requiring updates to affected `README.md` Mermaid diagram(s) and tables in the same commit/PR whenever networks, subnets, OVN peerings, forwards, hypervisors, containers, services, DNS routing, or CI/CD workflows change.
- [x] 2.2 Update `openspec/config.yaml` with minimal advisory guidance under `rules.tasks` and `operations.archive.guidance` reminding future OpenSpec changes to keep `README.md` diagrams and tables in sync (leaving `schema` and `skillsScope` unchanged).

## 3. Validation, GitHub Preview & Archive

- [x] 3.1 Verify all relative Markdown links exist, confirm zero secrets or decrypted vault values appear, and confirm zero retired components are depicted as active.
- [x] 3.2 Validate every fenced ` ```mermaid ` block for GitHub-safe syntax (quoted special-character labels, no HTML tags, theme-neutral styling; run an optional one-off Mermaid parse check if available without adding repo dependencies).
- [x] 3.3 Push `feat/readme-architecture-diagrams`, review rendered Mermaid diagrams directly on GitHub (light and dark themes), and fix any visual spacing or syntax issues spotted. *(Approved by user `2026-12-23`.)*
- [x] 3.4 Sync `repo-documentation-and-diagrams` into `openspec/specs/`, archive `readme-and-architecture-diagrams`, and check off the High Priority item in `openspec/ROADMAP.md`.
