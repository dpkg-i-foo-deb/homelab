## MODIFIED Requirements

### Requirement: Ansible and OpenTofu remain the sole source of truth for WireGuard and VPNs
Only WireGuard interfaces and VPN services declared in Ansible SHALL remain enabled, configured, or present on hypervisors and system containers, with hygiene assertions owned by their respective roles (`wireguard_underlay` / `wireguard_rescue` on hypervisors, `base` on containers).

#### Scenario: Hypervisors keep only Ansible-managed WireGuard interfaces
- **WHEN** `wireguard_underlay.yml` and `wireguard_rescue.yml` run on `co-axm1-hv-01` and `de-fsn1-hv-01`
- **THEN** `/etc/wireguard/` contains only `wg-ovn.conf` and `wg-rescue.conf` (`root:root`, `0600`), `wg show interfaces` reports only `wg-ovn` and `wg-rescue`, and no stray `wg-quick@*` unit runs
