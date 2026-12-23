# ovn-ic-fabric Specification

## Purpose

Establishes independent per-site OVS and OVN control planes interconnected via OVN-IC over the encrypted `wg-ovn` WireGuard underlay, providing autonomous Availability Zones, automatic inter-site route exchange, strict underlay-only exposure, and reboot-safe startup ordering without modifying Incus or existing bridges.

## Requirements

### Requirement: Independent per-site OVN Availability Zones
Each hypervisor site SHALL run its own independent local OVS and OVN control plane (`ovnnb_db`, `ovnsb_db`, `ovn-northd`, `ovn-controller`) with a unique Availability Zone name matching its site code (`co-axm1`, `de-fsn1`).

#### Scenario: Sites remain autonomous during WAN interruption
- **WHEN** connectivity between `co-axm1-hv-01` and `de-fsn1-hv-01` over `wg-ovn` is interrupted
- **THEN** each site's local OVN Northbound and Southbound databases remain healthy and continue serving local control-plane operations without quorum loss

#### Scenario: Unique Availability Zone names configured
- **WHEN** OVN-IC is applied to both hypervisors
- **THEN** `NB_Global . name` is `co-axm1` on `co-axm1-hv-01` and `de-fsn1` on `de-fsn1-hv-01`, and both AZs appear distinctly in `ovn-ic-sbctl show`

### Requirement: Geneve encapsulation and gateway chassis over wg-ovn
Each hypervisor SHALL configure OVS to encapsulate overlay traffic with Geneve over its `wg-ovn` underlay IP (`10.250.0.1` / `10.250.0.2`), enable encapsulation checksums, and mark itself as an OVN-IC interconnection gateway.

#### Scenario: OVS external IDs target the encrypted underlay
- **WHEN** the OVN-IC configuration is applied to an AZ node
- **THEN** OVS `external_ids` sets `ovn-remote=unix:/run/ovn/ovnsb_db.sock`, `ovn-encap-type=geneve`, `ovn-encap-ip=<wg-ovn-ip>`, `ovn-encap-csum=true`, `ovn-is-interconn=true`, and `system-id` matching `/etc/openvswitch/system-id.conf` before `ovn-host` and `ovn-ic` are started

#### Scenario: Distribution-managed system-id prevents Encap ownership conflicts
- **WHEN** the OVN-IC role runs or verifies a hypervisor node
- **THEN** `/etc/openvswitch/system-id.conf` remains authoritative (never overridden with inventory names), `ovn-sbctl show` registers that `Chassis` with the node's `wg-ovn` IP, and `Encap(geneve, <wg-ovn-ip>)` is owned exclusively by that `system-id`

#### Scenario: Pre-flight rejects missing wg-ovn address
- **WHEN** the playbook runs on a host where `wg-ovn` is down or lacks its expected `10.250.0.x` address
- **THEN** pre-flight checks fail before modifying OVS/OVN configuration

### Requirement: Automatic inter-site route advertisement and learning
Each Availability Zone SHALL advertise its local OVN router routes to the global OVN-IC databases and learn remote routes automatically so cross-site networks require no manual static routes.

#### Scenario: Global route exchange flags enabled
- **WHEN** OVN-IC is applied to `co-axm1-hv-01` and `de-fsn1-hv-01`
- **THEN** `NB_Global` has `options:ic-route-adv=true` and `options:ic-route-learn=true` on both sites

### Requirement: Underlay-only database exposure
Global OVN-IC databases (`IC-NB` on `6645/tcp` and `IC-SB` on `6646/tcp`) SHALL bind exclusively to the hub's `wg-ovn` IP (`10.250.0.1`), and local NB/SB databases SHALL remain on local Unix sockets rather than listening on public interfaces.

#### Scenario: No public OVSDB or Geneve exposure
- **WHEN** OVN-IC services are running on `de-fsn1-hv-01`
- **THEN** TCP ports `6645` and `6646` listen only on `10.250.0.1` (not `0.0.0.0` or `46.224.174.85`), and ports `6641` and `6642` do not listen on public interfaces

### Requirement: Reboot-safe startup ordering and isolation from Incus
OVN-IC services SHALL wait for `wg-quick@wg-ovn.service` on boot and recover automatically from transient failures, while leaving Incus daemon settings, existing bridges, and legacy VPN services untouched.

#### Scenario: Ordering dependency on WireGuard underlay
- **WHEN** a hypervisor reboots
- **THEN** `ovn-ic`, `ovn-controller` (and `ovn-ic-db` on `de-fsn1-hv-01`) wait for `wg-quick@wg-ovn.service` before starting and restart automatically on failure

#### Scenario: Existing Incus and VPN services stay untouched
- **WHEN** `deploy-ovn-ic` is applied to both hypervisors
- **THEN** Incus daemon OVN settings, existing Linux bridges (`10.0.x.0/24`, `10.0.25x.0/24`), and legacy `vpn-gateway` (`51820–51823/udp`) remain unchanged
