# Proposal

## Why

After migrating `co-axm1`'s `reverse_proxy` (`10.0.5.0/24`) and `dns` (`10.0.2.0/24`) networks onto isolated OVN switches behind `ovn-uplink` (`10.240.0.1/24`), home LAN clients can no longer route directly to Caddy's internal IP (`10.0.5.10`). All five `customDNS.mapping` records in `ansible/playbooks/templates/blocky/config.yml.j2` still return `10.0.5.10`, breaking LAN access to local services hosted behind `co-axm1-proxy`.

At the same time, `co-axm1-dns-lab` (`10.0.2.5`) shares the exact same Blocky template and serves internal OVN containers that pull images from `registry.baremetalcloud.org:5000` over local OVN peering (`reverse-proxy-peer`). Blindly rewriting every DNS container to `192.168.8.10` would break port `5000` pulls across `co-axm1` unless port `5000` were exposed on the hypervisor LAN IP.

## What Changes

- **Chained native Incus HTTP/HTTPS forwards on `co-axm1` (`infra/environments/cube-server/ovn.tofu`):**
  - Add a new `incus_network_forward.reverse_proxy_lan` resource on `reverse_proxy` (`listen_address = "10.240.0.242"`) forwarding `80/tcp`, `80/udp`, `443/tcp`, and `443/udp` to `10.0.5.10`.
  - Append `80/tcp`, `80/udp`, `443/tcp`, and `443/udp` → `10.240.0.242` to the **existing** `incus_network_forward.ovn_uplink_dns_home` resource (`listen_address = "192.168.8.10"` on `ovn-uplink`), preserving the live `53/tcp` and `53/udp` DNS forward rules (Incus permits only one forward object per `(network, listen_address)`).
  - Add `incus_network_forward.reverse_proxy_lan` to `ovn_uplink_dns_home`'s `depends_on` list and update its description to reflect both DNS and HTTP/HTTPS forwarding.
- **Split-horizon Blocky DNS mappings (`ansible/playbooks/templates/blocky/config.yml.j2` + `ansible/inventory/production/`):**
  - Parameterize the 5 `customDNS.mapping` records with `blocky_reverse_proxy_target`:
    - `co-axm1-dns-home` (`10.0.2.2`) → `192.168.8.10` (`hostvars['co-axm1-hv-01']['ansible_host']`).
    - `co-axm1-dns-vpn` (`10.0.2.4`) → `192.168.8.10` (`hostvars['co-axm1-hv-01']['ansible_host']`) *(to be revisited in the future HA ad-blocking VPN change)*.
    - `co-axm1-dns-lab` (`10.0.2.5`) → `10.0.5.10` (`hostvars['co-axm1-proxy']['ansible_host']`) so internal OVN containers retain direct local peering and `registry.baremetalcloud.org:5000` image pulls continue working without exposing port `5000` on `192.168.8.10`.
- **Ensure Blocky picks up config changes (`ansible/playbooks/dns.yml`):**
  - Restart/reload `blocky.service` when `/var/blocky/config.yml` changes (currently `dns.yml` only templates the file with no notify/restart).

### Out of Scope

- Exposing port `5000` (Zot registry API) on `192.168.8.10` — tracked on `openspec/ROADMAP.md` to re-validate Zot networking under OVN + ACLs.
- Changing `private_reverse_proxy_host: '10.0.5.10'` in `ansible/playbooks/group_vars/all.yml` or `de-fsn1-proxy`'s `/etc/hosts` entries (`ansible/playbooks/reverse_proxy.yml:271-282`), which traverse OVN-IC `edge-proxy` natively.
- Renaming `incus_network_forward.ovn_uplink_dns_home` (avoid unnecessary resource state churn on the live `192.168.8.10:53` forward).
- Refactoring `ansible/playbooks/dns.yml` into a dedicated role (tracked under the unified `site.yml` roadmap task).
- Modifying `de-fsn1` (`vps-hetzner`), GL.iNet router rules, `torrent.yml:35` stale DNS, or custom `nftables` rules.
- Creating distributed OVN Network ACLs (tracked separately in `openspec/ROADMAP.md`).

## Capabilities

### New Capabilities
- `co-axm1-lan-ingress`: Chained native `incus_network_forward` HTTP/HTTPS (`80`/`443` TCP+UDP) exposure of `co-axm1-proxy` via `192.168.8.10`, paired with split-horizon Blocky DNS resolution (`dns-home`/`dns-vpn` → `192.168.8.10`, `dns-lab` → `10.0.5.10`).

### Modified Capabilities
- *(None required; `incus-ovn-integration` and `ovn-remaining-networks-migration` already mandate `incus_network_forward` for LAN exposure of isolated OVN subnets without manual `nftables`.)*

## Impact

- **OpenTofu:** `infra/environments/cube-server/ovn.tofu` only (`0 to destroy`, additive port entries on `192.168.8.10` + one new forward on `reverse_proxy` `10.240.0.242`).
- **Ansible:** `ansible/playbooks/templates/blocky/config.yml.j2`, `ansible/playbooks/dns.yml`, `ansible/inventory/production/group_vars/dns_servers.yml`, and `ansible/inventory/production/host_vars/co-axm1-dns-lab/vars.yml`.
- **Availability / Risk:** Low risk; `192.168.8.10:53` DNS remains active throughout (in-place port list addition on `ovn_uplink_dns_home`), out-of-band SSH (`192.168.8.10:22`) and Incus API (`192.168.8.10:8443`) are untouched, and `co-axm1-dns-lab` keeps `10.0.5.10` intact for internal workloads and container registry pulls.
