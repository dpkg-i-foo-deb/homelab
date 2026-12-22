# inventory-naming Specification

## Purpose

Standardizes geographic site/availability-zone codes, hypervisor and system-container inventory hostnames, and orthogonal Ansible inventory groups across the hybrid homelab so humans, playbooks, monitoring, and OVN-IC share a clear, vendor-neutral naming scheme without disrupting running workloads.

## Requirements

### Requirement: Geographic site and availability-zone code convention
Each homelab site SHALL be identified by a lowercase `<country>-<code+index>` identifier using an ISO 3166-1 alpha-2 country code and an IATA airport or datacenter code, falling back to a short city abbreviation when no airport or datacenter code is appropriate.

#### Scenario: Existing on-premise and cloud sites
- **WHEN** the inventory defines the Armenia (Colombia) on-premise site and the Falkenstein (Germany) cloud site
- **THEN** they use site codes `co-axm1` (IATA `AXM`) and `de-fsn1` (datacenter code `FSN1`) respectively, matching future OVN-IC Availability Zone names

#### Scenario: Adding a site without a standard airport or datacenter code
- **WHEN** a new site has no suitable IATA or datacenter code
- **THEN** its site code falls back to `<country>-<short-city><index>` (lowercase, DNS-safe)

### Requirement: Hypervisor and system-container hostname patterns
Hypervisor inventory hostnames SHALL follow `<site>-hv-<nn>` with a two-digit numeric suffix to support multi-host scaling, while system-container inventory hostnames SHALL follow `<site>-<role>` without a numeric suffix unless multiple containers share the same role in one site.

#### Scenario: Hypervisor hosts carry numeric suffixes
- **WHEN** hypervisor nodes are registered in the inventory
- **THEN** `cube-hypervisor` is named `co-axm1-hv-01` and `hetzner-hypervisor` is named `de-fsn1-hv-01`, reserving `-02`, `-03`, etc. for additional hosts

#### Scenario: System containers omit numeric suffixes by default
- **WHEN** a single system container serves a role within a site
- **THEN** it uses `<site>-<role>` without a numeric suffix (e.g., `co-axm1-proxy`, `de-fsn1-proxy`, `co-axm1-mon`, `de-fsn1-sec`)

#### Scenario: Multiple containers sharing a role use descriptive suffixes
- **WHEN** a site runs multiple system containers for the same role (such as DNS)
- **THEN** each carries a descriptive suffix (`co-axm1-dns-home`, `co-axm1-dns-vpn`, `co-axm1-dns-lab`) rather than colliding on the same name

### Requirement: Orthogonal Ansible inventory grouping
The inventory SHALL separate location, hosting tier, and functional role into distinct groups instead of encoding vendor names or hardware nicknames in group names.

#### Scenario: Site, tier, and role groups replace legacy vendor groups
- **WHEN** inventory groups are queried
- **THEN** hosts are grouped by site (`site_co_axm1`, `site_de_fsn1`), hosting tier (`onprem`, `cloud`), and functional role (e.g., `hypervisors`, `wireguard_underlay`, `reverse_proxy_servers`), and legacy groups `cube_server` and `hetzner_vps` are removed

#### Scenario: Per-site variables follow site group names
- **WHEN** site-scoped variables such as `registry_url` are loaded
- **THEN** they load from `ansible/inventory/production/group_vars/site_co_axm1.yml` and `ansible/inventory/production/group_vars/site_de_fsn1.yml` rather than legacy `ansible/playbooks/group_vars/` files

### Requirement: Non-disruptive inventory aliasing and reference consistency
Renaming inventory identifiers SHALL preserve existing `ansible_host` IP addresses and SHALL update all in-repo playbook, template, role-default, and `host_vars` references so zero dangling legacy hostnames remain.

#### Scenario: Live hosts and OpenTofu state remain untouched
- **WHEN** the inventory migration is applied in the repository
- **THEN** all `ansible_host` IPs, live Incus container names, OS hostnames, and `infra/environments/` OpenTofu configurations remain unchanged

#### Scenario: Playbooks and templates resolve cleanly
- **WHEN** syntax checks and reference scans run across `ansible/`
- **THEN** every `hosts:` target and `hostvars[...]` lookup uses the new inventory hostname, and no dangling references to legacy hostnames or groups remain
