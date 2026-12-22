# Design

## Context

See [proposal.md](proposal.md) for motivation. Observed repository inventory state:

- `ansible/inventory/production/hosts.yaml` currently defines 20 hosts (`2` hypervisors, `18` system containers) and groups `cube_server` / `hetzner_vps`.
- `ansible/playbooks/group_vars/cube_server.yml` and `hetzner_vps.yml` define `registry_url` (`:5000` for on-prem, `:443` for cloud).
- `ansible/inventory/production/host_vars/{hetzner-hypervisor,cube-hypervisor}/` hold `vars.yml` and encrypted `vault.yml` (created for the live `wg-ovn` underlay on `10.250.0.0/24`, port `51830`).
- `ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/wireguard_underlay/defaults/main.yml` and `ansible/inventory/production/group_vars/wireguard_underlay.yml` reference `wg_hub_host: hetzner-hypervisor`.
- Playbooks and templates referencing specific inventory hostnames:
  - `ansible/playbooks/monitoring.yml` (`cube-monitor`)
  - `ansible/playbooks/remote.yml` (`hetzner-remote`)
  - `ansible/playbooks/reverse_proxy.yml` (`cube-reverse-proxy`, `hetzner-reverse-proxy`)
  - `ansible/playbooks/security.yml` (`hetzner-security`)
  - `ansible/playbooks/vpn.yml` (`hetzner-vpn`)
  - `ansible/playbooks/templates/blocky/config.yml.j2` (`cube-reverse-proxy`)
  - `ansible/playbooks/templates/caddy/sites/home-server/{code-server,grafana,immich,navidrome,woodpecker,zot}.caddy.j2`
  - `ansible/playbooks/templates/caddy/sites/vps/{headscale,keycloak,termix,trilium,vaultwarden}.caddy.j2`

## Goals / Non-Goals

**Goals:**
- Establish a durable, vendor-neutral naming standard that scales across future sites and hosts and doubles cleanly as OVN-IC Availability Zone names (`co-axm1`, `de-fsn1`).
- Keep hypervisors numerically indexed (`-01`, `-02`) and system containers clean without numeric suffixes (since HA lives across hosts rather than duplicate containers on one host).
- Replace vendor/nickname groups with orthogonal `site_*`, `onprem`/`cloud`, and role groups.
- Migrate all Ansible references cleanly with zero downtime and zero edits to live Incus containers or OpenTofu state.

**Non-Goals:**
- Renaming running Incus container names, OS hostnames, or `infra/environments/` OpenTofu resources.
- Changing any IP address, subnet, WireGuard key, port (`51830`), or `wg-ovn` config on live hosts.
- Modifying `.woodpecker/` CI pipelines or `ansible/playbooks/site.yml` imports (no playbook filenames change).
- Deploying OVS/OVN/OVN-IC (handled in the follow-up `deploy-ovn-ic` change).

## Decisions

### 1. Site / Availability Zone Codes
- Pattern: `<country>-<code+index>` using ISO 3166-1 alpha-2 country code + IATA airport or datacenter code (fallback: short city name when no airport/DC code fits).
  - **`co-axm1`** — Armenia, Quindío, Colombia (`AXM` = El Edén International Airport; `onprem`)
  - **`de-fsn1`** — Falkenstein, Germany (`FSN1` = Hetzner datacenter code; `cloud`)
- Future examples: `fi-hel1` (Helsinki), `us-iad1` (Ashburn), or `co-arm1` / `co-bog1` if a fallback/different city is added.
- Both codes are lowercase, DNS-safe, RFC 1123 compliant, and directly reusable as OVN-IC `NB_Global . name` values.
- *Alternative considered*: Keeping `cube` / `hetzner`. Rejected because hardware nicknames and vendor names don't scale when replacing hardware or adding another cloud provider.

### 2. Full Hostname Mapping Table (20 Hosts)

#### Hypervisors (`<site>-hv-<nn>`)
| Legacy Name | New Inventory Hostname | `ansible_host` | Site | Tier | Metadata / Note |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `cube-hypervisor` | **`co-axm1-hv-01`** | `192.168.8.10` | `site_co_axm1` | `onprem` | `wg_address: 10.250.0.2/24`, `provider: self_hosted` |
| `hetzner-hypervisor` | **`de-fsn1-hv-01`** | `46.224.174.85` | `site_de_fsn1` | `cloud` | `wg_address: 10.250.0.1/24`, `provider: hetzner` |

#### System Containers (`<site>-<role>` or `<site>-<role>-<qualifier>`)
| Legacy Name | New Inventory Hostname | `ansible_host` | Site | Tier | Role Group |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `cube-bastion` | **`co-axm1-bastion`** | `10.0.1.10` | `site_co_axm1` | `onprem` | `bastions` |
| `cube-vpn-gateway` | **`co-axm1-vpn-gw`** | `10.0.6.20` | `site_co_axm1` | `onprem` | `vpn_gateways` |
| `cube-registry` | **`co-axm1-reg`** | `10.0.0.14` | `site_co_axm1` | `onprem` | `registry_servers` |
| `cube-code` | **`co-axm1-code`** | `10.0.0.15` | `site_co_axm1` | `onprem` | `code` |
| `cube-home-dns` | **`co-axm1-dns-home`** | `10.0.2.2` | `site_co_axm1` | `onprem` | `dns_servers` |
| `cube-vpn-dns` | **`co-axm1-dns-vpn`** | `10.0.2.4` | `site_co_axm1` | `onprem` | `dns_servers` |
| `cube-homelab-dns` | **`co-axm1-dns-lab`** | `10.0.2.5` | `site_co_axm1` | `onprem` | `dns_servers` |
| `cube-automation` | **`co-axm1-ci`** | `10.0.1.11` | `site_co_axm1` | `onprem` | `automation_servers` |
| `cube-streaming` | **`co-axm1-media`** | `10.0.0.13` | `site_co_axm1` | `onprem` | `streaming` |
| `cube-reverse-proxy` | **`co-axm1-proxy`** | `10.0.5.10` | `site_co_axm1` | `onprem` | `reverse_proxy_servers` |
| `cube-monitor` | **`co-axm1-mon`** | `10.0.7.10` | `site_co_axm1` | `onprem` | `monitoring_servers` |
| `hetzner-remote` | **`de-fsn1-remote`** | `10.0.251.10` | `site_de_fsn1` | `cloud` | `remote_access_servers` |
| `hetzner-vpn-gateway` | **`de-fsn1-vpn-gw`** | `10.0.252.20` | `site_de_fsn1` | `cloud` | `vpn_gateways` |
| `hetzner-vpn` | **`de-fsn1-vpn`** | `10.0.254.12` | `site_de_fsn1` | `cloud` | `vpn_servers` |
| `hetzner-security` | **`de-fsn1-sec`** | `10.0.254.10` | `site_de_fsn1` | `cloud` | `security` |
| `hetzner-reverse-proxy` | **`de-fsn1-proxy`** | `10.0.253.10` | `site_de_fsn1` | `cloud` | `reverse_proxy_servers` |
| `hetzner-knowledge` | **`de-fsn1-km`** | `10.0.254.11` | `site_de_fsn1` | `cloud` | `knowledge_management` |
| `hetzner-monitor` | **`de-fsn1-mon`** | `10.0.251.11` | `site_de_fsn1` | `cloud` | `monitoring_servers` |

- *Alternative considered*: Adding `-01` to every system container. Rejected per design discussion: availability is achieved across multiple hosts/sites, not duplicate containers on one hypervisor; keeping containers suffix-free keeps names shorter and cleaner.

### 3. Orthogonal Inventory Groups & Site `group_vars`
- **Site groups**: `site_co_axm1`, `site_de_fsn1` (replaces `cube_server`, `hetzner_vps`).
- **Hosting tier groups**: `onprem` (children: `site_co_axm1`) and `cloud` (children: `site_de_fsn1`). Using `children:` keeps site membership declared in exactly one place!
- **Role groups**: keep existing role groups unchanged (`hypervisors`, `wireguard_underlay`, `bastions`, `vpn_gateways`, `dns_servers`, etc.) so existing playbooks targeting groups keep working cleanly.
- **Move `registry_url` site vars**:
  - `ansible/playbooks/group_vars/cube_server.yml` → `ansible/inventory/production/group_vars/site_co_axm1.yml`
  - `ansible/playbooks/group_vars/hetzner_vps.yml` → `ansible/inventory/production/group_vars/site_de_fsn1.yml`
  - Keeps inventory-adjacent vars consistent with `group_vars/wireguard_underlay.yml` and `host_vars/<host>/`.

### 4. WireGuard Underlay Host Rename Safety
- Moving `host_vars/hetzner-hypervisor/` → `host_vars/de-fsn1-hv-01/` and `host_vars/cube-hypervisor/` → `host_vars/co-axm1-hv-01/` keeps ciphertext completely intact.
- **Important edge case**: If the user populated the optional `vault_wg_preshared_keys` dictionary inside either encrypted `vault.yml`, the dictionary keys use peer inventory hostnames (`cube-hypervisor` / `hetzner-hypervisor`). Because agents cannot decrypt `vault.yml`, `tasks.md` includes an explicit user-check step to rename those keys if PSKs are present (or leave `vault.yml` untouched if only `vault_wg_private_key` is stored).
- Updating `wg_hub_host` in `group_vars/wireguard_underlay.yml` and `roles/wireguard_underlay/defaults/main.yml` ensures `wg.conf.j2` renders byte-for-byte identical `/etc/wireguard/wg-ovn.conf` content (apart from `# Peer:` / `# Hub:` comments) — zero disruption to the live tunnel!

## Risks / Trade-offs

- **[Risk] Missed `hostvars['...']` lookup breaks a Caddy or Blocky template at deploy time** → Mitigation: Run a repo-wide grep for all 20 legacy hostnames + 2 legacy groups plus `ansible-playbook --syntax-check` across `site.yml` and standalone playbooks.
- **[Risk] Encrypted `vault_wg_preshared_keys` still keyed by old hostname silently omits `PresharedKey` from rendered `wg-ovn.conf`** → Mitigation: Explicit user verification step in `tasks.md` to inspect both `vault.yml` files with `ansible-vault edit` if PSKs are configured, and compare `--check --diff` before applying.
- **[Risk] Woodpecker deploys `site.yml` from `main` while names are half-migrated** → Mitigation: Perform the entire migration on the `feat/ovn-ic` feature branch and merge atomically only after syntax-check, lint, and dry-run pass.

## Migration Plan

1. Rename hosts and groups in `ansible/inventory/production/hosts.yaml` (using `children:` for `onprem`/`cloud`).
2. Move `host_vars/` directories and migrate `cube_server.yml`/`hetzner_vps.yml` into `inventory/production/group_vars/site_*.yml`.
3. Update `wg_hub_host` and all playbook/template/role-doc references in one atomic commit on `feat/ovn-ic`.
4. Verify with `ansible-inventory --graph`, `ansible-inventory --host` (for `co-axm1-hv-01`, `de-fsn1-hv-01`, `co-axm1-proxy`, `de-fsn1-proxy`), repo-wide legacy-name grep, `ansible-playbook --syntax-check`, and `ansible-lint`.
5. User checks whether `vault_wg_preshared_keys` exists in either `vault.yml` and updates peer key names if so.
6. **Rollback**: Single `git revert` restores every legacy hostname and `host_vars/` path cleanly; live servers and OpenTofu state are never touched.
