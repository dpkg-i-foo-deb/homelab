# network-state-hygiene Specification

## Purpose

Establishes Ansible and OpenTofu as the sole source of truth for WireGuard tunnels, VPN services, static routes, policy-routing rules/tables, and virtual links across both hypervisors and all active system containers, removing untracked legacy artifacts without disrupting `wg-ovn`, OVN/OVN-IC, Headscale, or out-of-band hypervisor access.

## Requirements

### Requirement: Mandatory read-only live audit before network cleanup
Before any live interface, tunnel, route, routing table, VPN service, or network-manager configuration is modified or removed, operators SHALL collect a complete read-only inventory across both hypervisors (`co-axm1-hv-01`, `de-fsn1-hv-01`) and all 16 active system containers.

#### Scenario: Untracked network state is fully inventoried prior to deletion
- **WHEN** Phase 0 discovery runs on both hypervisors and containers
- **THEN** active network managers, `/etc/wireguard/*`, `wg-quick@*` units, VPN packages/services, `ip -d link show`, `ip -4/-6 route show table all`, `ip rule show`, `/etc/iproute2/rt_tables*`, and `nft list tables` are captured and reviewed before producing exact per-host removal lists (with zero blind wildcard deletions)

### Requirement: Ansible and OpenTofu remain the sole source of truth for WireGuard and VPNs
Only WireGuard interfaces and VPN services declared in Ansible SHALL remain enabled, configured, or present on hypervisors and system containers, with hygiene assertions owned by their respective roles (`wireguard_underlay` on hypervisors, `base` on containers).

#### Scenario: Hypervisors keep only wg-ovn
- **WHEN** cleanup completes on `co-axm1-hv-01` and `de-fsn1-hv-01` and `wireguard_underlay.yml` runs
- **THEN** `/etc/wireguard/` contains only `wg-ovn.conf` (`root:root`, `0600`), `wg show interfaces` reports only `wg-ovn`, no stray `wg-quick@*` unit runs, and untracked tunnels/configs such as `wg_rescue` and leftover manual `key_*` files are removed

#### Scenario: System containers have no untracked WireGuard tunnels or host VPN daemons
- **WHEN** cleanup completes across all 16 active system containers and `base.yml --tags verify` runs
- **THEN** no container has an active or enabled untracked WireGuard tunnel (including `wg_admin` on `co-axm1-bastion`), `/etc/wireguard/` is empty or absent, and no unused host-level VPN daemon is running (while `de-fsn1-vpn`'s Ansible-managed Headscale Quadlet remains untouched)

### Requirement: No stale untracked static routes, policy rules, routing tables, or links remain
Hypervisors and system containers SHALL contain no manual or leftover static routes, policy-routing rules, custom routing tables, or orphaned virtual network interfaces belonging to retired legacy bridges or VPNs.

#### Scenario: Retired legacy subnet routes and links are absent
- **WHEN** cleanup and verification run across the active fleet (`ovn_ic.yml` and `base.yml`)
- **THEN** no routes targeting retired subnets (`10.0.6.0/24`, `10.0.252.0/24`, `10.0.200.0/22`, `10.0.202.0/24`, `10.0.203.0/24`) or orphaned legacy bridge/VPN links remain, and `ovn-uplink`, `br-int`, `ovs-system`, `genev_sys_6081`, `incusovn*`, `veth*`, `tap*`, `wg-ovn`, `enp4s0`, and `eth0` remain intact

### Requirement: Out-of-band hypervisor access and live fabric stay protected during cleanup
Cleanup tasks and verification checks SHALL preserve direct hypervisor SSH access (`192.168.8.10` and `46.224.174.85`) and active OVN/OVN-IC connectivity throughout execution.

#### Scenario: Fabric and fleet health remain green after cleanup
- **WHEN** cleanup finishes on containers and both hypervisors
- **THEN** `wireguard_underlay.yml`, `ovn_ic.yml`, and `base.yml --tags verify` pass with zero errors, `ansible all -m ping --ask-vault-pass` returns `18/18` `SUCCESS`, and `ovn-uplink` (`10.240.0.1/24`) and `wg-ovn` (`10.250.0.2/24`) retain their addresses
