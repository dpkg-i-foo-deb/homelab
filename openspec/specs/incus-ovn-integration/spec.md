# incus-ovn-integration Specification

## Purpose

Wires both independent Incus deployments (`co-axm1` and `de-fsn1`) into the verified OVN-IC fabric via OpenTofu (`lxc/incus` `1.2.1`) using dedicated parallel uplink bridges and an isolated peered smoke-test OVN network, proving cross-site SDN connectivity without touching any existing production network or workload.

## Requirements

### Requirement: Declarative Incus OVN-IC integration targeting wg-ovn
Both Incus environments SHALL declare the global OVN-IC network integration in OpenTofu using `incus_network_integration` while relying on Incus's built-in default local OVN northbound Unix socket (`unix:/run/ovn/ovnnb_db.sock`).

#### Scenario: Global OVN-IC integration targets wg-ovn only
- **WHEN** `incus_network_integration` named `ovn-ic` is applied on both sites
- **THEN** it uses `type = "ovn"` with `"ovn.northbound_connection" = "tcp:10.250.0.1:6645"` and `"ovn.southbound_connection" = "tcp:10.250.0.1:6646"`, never referencing public IPs or `0.0.0.0`

#### Scenario: Local northbound socket uses Incus default without incus_server drift
- **WHEN** both environments are managed with `lxc/incus` `1.2.1`
- **THEN** `network.ovn.northbound_connection` is left unset (not declared via `incus_server`) so Incus uses `unix:/run/ovn/ovnnb_db.sock` without triggering API default-stripping errors

#### Scenario: Peer-name keyed OVN-IC integration bridges mismatched-name networks
- **WHEN** differently named networks across sites require direct OVN-IC routing (such as `de-fsn1` `dmz` ↔ `co-axm1` `reverse_proxy`, or `de-fsn1` `management` ↔ `co-axm1` `dns`/`monitoring`/`torrent`/`untrusted`)
- **THEN** a companion `incus_network_integration` named `ovn-ic-peer` (`ovn.transit.pattern = "ts-incus-{{ integrationName }}-{{ projectName }}-{{ peerName }}"`) targets the same `10.250.0.1:6645/6646` endpoints without altering existing `ovn-ic` transit switches

### Requirement: Dedicated parallel uplink bridges preserve production networks
Each site SHALL provision a dedicated, non-overlapping uplink bridge (`ovn-uplink`) with DHCPv4 disabled, `ipv4.ovn.ranges`, and `ipv4.routes` covering all of its migrated OVN subnets rather than attaching OVN routers to existing legacy bridges. Because Incus installs `ipv4.routes` on managed `type = "bridge"` uplinks as `scope link` entries (without `via <router-ip>`), OVN container IPs remain isolated from direct inbound access from legacy bridges and the host LAN unless explicitly exposed via `incus_network_forward` or peered on OVN.

#### Scenario: Non-overlapping parallel uplink allocation
- **WHEN** all workload bridges are migrated onto OVN in both environments (with legacy `transit` retired)
- **THEN** `co-axm1` uses `10.240.0.1/24` (`ipv4.nat = true`, `ipv4.dhcp = false`, `ipv4.ovn.ranges = "10.240.0.10-10.240.0.250"`, `ipv4.routes = "10.242.1.0/24,10.0.1.0/24,10.0.8.0/24,10.0.5.0/24,10.0.7.0/24,10.0.2.0/24,10.0.0.0/24,10.0.4.0/24"`) and `de-fsn1` uses `10.241.0.1/24` (`ipv4.nat = true`, `ipv4.dhcp = false`, `ipv4.ovn.ranges = "10.241.0.10-10.241.0.250"`, `ipv4.routes = "10.242.2.0/24,10.0.251.0/24,10.0.253.0/24,10.0.254.0/24"`), with each CIDR added incrementally only after its legacy bridge was deleted

#### Scenario: Bridged uplink preserves pure-VPC isolation for OVN container IPs
- **WHEN** the host LAN or any unmigrated legacy bridge tries to connect directly to an OVN container IP without an `incus_network_forward` or local OVN peer
- **THEN** direct inbound routing is isolated by design, while outbound traffic from OVN containers SNATs via `ovn-uplink` and cross-site OVN-to-OVN traffic traverses OVN-IC with native source IPs

### Requirement: MTU-safe isolated OVN smoke-test network and remote peering
Each site SHALL create an isolated `ovn-smoke` network (`type = "ovn"`) backed by `ovn-uplink` with `ipv4.nat = true` (so outbound internet SNATs to `ovn-uplink` while cross-site OVN-IC traffic keeps native source IPs) and explicit `bridge.mtu = "1360"`, and peer it remotely to `ovn-ic` so OVN-IC automatically creates a shared Transit Switch across both regions.

#### Scenario: Explicit MTU prevents silent Geneve fragmentation drops
- **WHEN** `ovn-smoke` is created on `co-axm1` and `de-fsn1`
- **THEN** both networks set `"ipv4.nat" = true` and `"bridge.mtu" = "1360"` (overriding Incus's `1442` default for the `1420`-byte `wg-ovn` underlay) and use non-overlapping subnets (`10.242.1.1/24` and `10.242.2.1/24`)

#### Scenario: Outbound internet NAT stays scoped to the uplink port
- **WHEN** an instance on `ovn-smoke` reaches the public internet versus a peer across `ovn-ic`
- **THEN** internet egress SNATs to the `ovn-uplink` pool (`10.240.0.x` / `10.241.0.x`) and succeeds via `pstrt.ovn-uplink`, while cross-site `10.242.1.2 ↔ 10.242.2.2` preserves its native source IP

#### Scenario: Matching names align the default OVN-IC transit switch
- **WHEN** `incus_network_peer` (`name = "ovn-ic-peer"`, `type = "remote"`, `target_integration = "ovn-ic"`) is applied on both sites
- **THEN** both sites share matching integration (`ovn-ic`), project (`default`), and network (`ovn-smoke`) names so OVN-IC generates `ts-incus-ovn-ic-default-ovn-smoke` and exchanges routes automatically

#### Scenario: Existing workloads and production networks remain untouched
- **WHEN** `add-parallel-ovn-networks` is applied on the bastion
- **THEN** no existing production bridge (`management`, `trusted`, `dns`, `monitoring`, `reverse-proxy`, `dmz`, `transit`, `torrent`, `untrusted`) is modified or peered, and no existing container NIC is changed
