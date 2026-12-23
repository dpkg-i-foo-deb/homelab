# repo-documentation-and-diagrams Specification

## Purpose

Establishes `README.md` as the readable, visual, GitHub-native entry point for the homelab repository—embedding accurate, modular Mermaid diagrams of networking, ingress/DNS, workloads, and CI/CD—and enforces a lightweight living-documentation contract so architecture changes keep diagrams and tables synchronized.

## Requirements

### Requirement: GitHub-friendly README presents accurate homelab architecture and layout
The repository root `README.md` SHALL document both Incus deployments (`co-axm1` and `de-fsn1`), active networks and CIDRs, active system containers and services, repository layout, safety/workflow conventions, validation commands, and links to `AGENTS.md`, `openspec/ROADMAP.md`, and `openspec/specs/`.

#### Scenario: README content matches repository sources without secrets
- **WHEN** `README.md` is authored from `infra/environments/`, `ansible/inventory/production/hosts.yaml`, `ansible/playbooks/`, `.woodpecker/`, and `openspec/specs/`
- **THEN** every hypervisor, OVN network CIDR, `incus_network_forward` mapping, active container IP, and service matches the committed IaC, retired components (`transit`, `vpn-gateway`, legacy Linux bridges, `wg_rescue`, `wg_admin`) are not depicted as active, and zero secrets, credentials, or decrypted Ansible Vault values appear

### Requirement: Modular Mermaid diagrams render cleanly on GitHub
`README.md` SHALL include focused, GitHub-compatible Mermaid diagrams rather than a single monolithic graph:
1. Multi-site network and OVN-IC fabric (`wg-ovn` underlay, `ovn-uplink` bridges, workload networks, `ovn-ic` and `ovn-ic-peer` transit switches, same-site local peerings).
2. Ingress and split-horizon DNS flow (home LAN `192.168.8.10:53/80/443` chained forwards, public internet `de-fsn1` `80/443` chained forwards, Blocky DoH upstreams, and `dns-lab` `10.0.2.5` → `10.0.5.10` split-horizon resolution).
3. Workloads and services map across all active system containers on both sites.
4. IaC and CI/CD delivery workflow (feature branch → PR → `main` → Woodpecker CI → Ansible + bastion-managed OpenTofu).

#### Scenario: Diagrams use GitHub-safe Mermaid syntax
- **WHEN** Mermaid fenced code blocks in `README.md` are checked for GitHub compatibility
- **THEN** every diagram uses a supported type (`flowchart` / `graph` / `sequenceDiagram`), quotes node labels containing parentheses, colons, slashes, or brackets, avoids HTML tags inside labels, avoids hardcoded light/dark-only colors that break theme readability, and remains compact enough to scan without extreme zoom

### Requirement: Living-documentation rule keeps diagrams synchronized with code changes
Repository conventions SHALL require updating `README.md` Mermaid diagrams and reference tables in the same change/PR whenever an architecture-affecting change is made.

#### Scenario: AGENTS.md and OpenSpec config codify diagram maintenance
- **WHEN** `readme-and-architecture-diagrams` is implemented
- **THEN** `AGENTS.md` states that any change altering networks, subnets, OVN peerings, `incus_network_forward` rules, hypervisors, containers, deployed services, DNS routing, or CI/CD workflows MUST update the affected `README.md` diagram(s) and tables in the same commit/PR, and `openspec/config.yaml` includes matching advisory guidance for future OpenSpec tasks and archives

#### Scenario: Non-architectural changes are not burdened unnecessarily
- **WHEN** a change only adjusts internal logic, refactors comments, or bumps a patch version without changing topology, ports, DNS, services, or CI/CD flow
- **THEN** no `README.md` diagram edit is required
