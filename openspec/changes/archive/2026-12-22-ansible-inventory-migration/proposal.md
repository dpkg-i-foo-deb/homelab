# Proposal

## Why

Current Ansible inventory names (`cube-hypervisor`, `hetzner-hypervisor`, `cube_server`, `hetzner_vps`) mix hardware nicknames and cloud vendor names instead of geographic regions, which will become unclear as additional on-premise or cloud hosts are added and when configuring OVN-IC Availability Zones (`NB_Global . name`). Standardizing regions, hosts, and system containers now—before deploying OVS/OVN-IC—gives humans, playbooks, monitoring, and OVN-IC a single vendor-neutral naming scheme without renaming live Incus containers or breaking OpenTofu state.

## What Changes

- **BREAKING (inventory identifiers)** Rename Ansible inventory hosts, `host_vars/` directories, and site groups in `ansible/inventory/production/hosts.yaml` to a vendor-neutral `<country>-<site>` naming scheme using IATA airport/DC codes (falling back to a short city name where no airport/DC code fits):
  - **Availability Zones / Sites**: `co-axm1` (on-premise — Armenia, Quindío, Colombia; IATA `AXM`) and `de-fsn1` (cloud — Falkenstein, Germany; DC code `FSN1`).
  - **Hypervisors (numeric suffix for multi-host scaling)**: `cube-hypervisor` → `co-axm1-hv-01`, `hetzner-hypervisor` → `de-fsn1-hv-01`.
  - **System containers (no numeric suffix by default; disambiguator only when multiple share a role)**: `cube-bastion` → `co-axm1-bastion`, `cube-code` → `co-axm1-code`, `cube-automation` → `co-axm1-ci`, `cube-registry` → `co-axm1-reg`, `cube-streaming` → `co-axm1-media`, `cube-reverse-proxy` → `co-axm1-proxy`, `cube-monitor` → `co-axm1-mon`, `cube-vpn-gateway` → `co-axm1-vpn-gw`, `cube-home-dns` → `co-axm1-dns-home`, `cube-vpn-dns` → `co-axm1-dns-vpn`, `cube-homelab-dns` → `co-axm1-dns-lab`, `hetzner-remote` → `de-fsn1-remote`, `hetzner-vpn-gateway` → `de-fsn1-vpn-gw`, `hetzner-vpn` → `de-fsn1-vpn`, `hetzner-security` → `de-fsn1-sec`, `hetzner-reverse-proxy` → `de-fsn1-proxy`, `hetzner-knowledge` → `de-fsn1-km`, `hetzner-monitor` → `de-fsn1-mon`.
- Replace vendor/nickname inventory groups (`cube_server`, `hetzner_vps`) with orthogonal groups: site groups (`site_co_axm1`, `site_de_fsn1`), hosting tier groups (`onprem`, `cloud`), and functional role groups (existing `hypervisors`, `wireguard_underlay`, `reverse_proxy_servers`, etc.).
- Migrate `ansible/playbooks/group_vars/cube_server.yml` and `ansible/playbooks/group_vars/hetzner_vps.yml` (`registry_url`) to `ansible/inventory/production/group_vars/site_co_axm1.yml` and `site_de_fsn1.yml`.
- Move `host_vars/hetzner-hypervisor/` → `host_vars/de-fsn1-hv-01/` and `host_vars/cube-hypervisor/` → `host_vars/co-axm1-hv-01/`, update `wg_hub_host` in `group_vars/wireguard_underlay.yml` and `defaults/main.yml`, and flag encrypted `vault_wg_preshared_keys` peer keys for user update if PSKs are present.
- Update all `hosts:` and `hostvars['...']` references across playbooks (`monitoring.yml`, `remote.yml`, `reverse_proxy.yml`, `security.yml`, `vpn.yml`), Caddy templates, Blocky DNS template, and `wireguard_underlay` role docs.
- Keep live Incus container names, OS hostnames, IP addresses, OpenTofu files (`infra/environments/`), and Woodpecker pipelines untouched; this change is strictly an Ansible inventory and naming-convention standardization.

## Capabilities

### New Capabilities
- `inventory-naming`: Defines the vendor-neutral site/AZ code convention (IATA/DC codes with short-city fallback), hypervisor and system-container hostname patterns, orthogonal Ansible inventory groups (site, tier, role), and safe mapping to unchanged live IPs and Incus instances.

### Modified Capabilities
- `wireguard-underlay`: Updates the hub and spoke inventory host identifiers referenced by the underlay spec from `hetzner-hypervisor` / `cube-hypervisor` to `de-fsn1-hv-01` / `co-axm1-hv-01` (behavior, port `51830`, subnet `10.250.0.0/24`, MTU `1420`, and `wg-ovn` interface remain unchanged).

## Impact

- **Ansible inventory & vars**: `ansible/inventory/production/hosts.yaml`, `ansible/inventory/production/group_vars/{wireguard_underlay,site_co_axm1,site_de_fsn1}.yml`, `ansible/inventory/production/host_vars/{de-fsn1-hv-01,co-axm1-hv-01}/`, removal of `ansible/playbooks/group_vars/{cube_server,hetzner_vps}.yml`.
- **Playbooks & templates**: `ansible/playbooks/{monitoring,remote,reverse_proxy,security,vpn}.yml`, `ansible/playbooks/templates/blocky/config.yml.j2`, `ansible/playbooks/templates/caddy/sites/home-server/*.caddy.j2`, `ansible/playbooks/templates/caddy/sites/vps/*.caddy.j2`.
- **Role defaults & docs**: `ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/wireguard_underlay/{defaults/main.yml,README.md}`.
- **User follow-up (encrypted vault)**: If `vault_wg_preshared_keys` is used inside either `vault.yml`, rename the peer map key from `cube-hypervisor`/`hetzner-hypervisor` to `co-axm1-hv-01`/`de-fsn1-hv-01`.
- **Unchanged**: Running Incus container names, OS hostnames, IP allocations, `infra/environments/` OpenTofu configs/state, and `.woodpecker/` pipelines.
