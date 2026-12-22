# Spec Delta

## Purpose

Wires both independent Incus deployments (`co-axm1` and `de-fsn1`) into the verified OVN-IC fabric via OpenTofu (`lxc/incus` `v1.0.2`) using dedicated parallel uplink bridges and an isolated peered smoke-test OVN network, proving cross-site SDN connectivity without touching any existing production network or workload.

## ADDED Requirements

### Requirement: Declarative Incus-to-OVN daemon and integration configuration
Both Incus environments SHALL declare local OVN northbound connectivity and the global OVN-IC network integration in OpenTofu using `incus_server` and `incus_network_integration`.

#### Scenario: Local OVN northbound socket configured safely
- **WHEN** `incus_server` is applied in each OpenTofu environment
- **THEN** `"network.ovn.northbound_connection"` points to `"unix:/run/ovn/ovnnb_db.sock"`, and removing the resource only unsets that key without affecting unmanaged server settings

#### Scenario: Global OVN-IC integration targets wg-ovn only
- **WHEN** `incus_network_integration` named `ovn-ic` is applied on both sites
- **THEN** it uses `type = "ovn"` with `"ovn.northbound_connection" = "tcp:10.250.0.1:6645"` and `"ovn.southbound_connection" = "tcp:10.250.0.1:6646"`, never referencing public IPs or `0.0.0.0`

### Requirement: Dedicated parallel uplink bridges preserve production networks
Each site SHALL provision a dedicated, non-overlapping uplink bridge (`ovn-uplink`) with `ipv4.ovn.ranges` rather than attaching OVN routers to existing production bridges.

#### Scenario: Non-overlapping parallel uplink allocation
- **WHEN** `ovn-uplink` is created in both environments
- **THEN** `co-axm1` uses `10.240.0.1/24` (`ipv4.ovn.ranges = "10.240.0.10-10.240.0.250"`) and `de-fsn1` uses `10.241.0.1/24` (`ipv4.ovn.ranges = "10.241.0.10-10.241.0.250"`), leaving all existing `10.0.x.0/24` and `10.0.25x.0/24` bridges untouched

### Requirement: MTU-safe isolated OVN smoke-test network and remote peering
Each site SHALL create an isolated `ovn-smoke` network (`type = "ovn"`) backed by `ovn-uplink` with explicit `bridge.mtu = "1360"` and peer it remotely to `ovn-ic` so OVN-IC automatically creates a shared Transit Switch across both regions.

#### Scenario: Explicit MTU prevents silent Geneve fragmentation drops
- **WHEN** `ovn-smoke` is created on `co-axm1` and `de-fsn1`
- **THEN** both networks set `"bridge.mtu" = "1360"` (overriding Incus's `1442` default for the `1420`-byte `wg-ovn` underlay) and use non-overlapping subnets (`10.242.1.1/24` and `10.242.2.1/24`)

#### Scenario: Matching names align the default OVN-IC transit switch
- **WHEN** `incus_network_peer` (`type = "remote"`, `target_integration = "ovn-ic"`) is applied on both sites
- **THEN** both sites share matching integration (`ovn-ic`), project (`default`), and network (`ovn-smoke`) names so OVN-IC generates `ts-incus-ovn-ic-default-ovn-smoke` and exchanges routes automatically

#### Scenario: Existing workloads and production networks remain untouched
- **WHEN** `add-parallel-ovn-networks` is applied on the bastion
- **THEN** no existing production bridge (`management`, `trusted`, `dns`, `monitoring`, `reverse-proxy`, `dmz`, `transit`, `torrent`, `untrusted`) is modified or peered, and no existing container NIC is changed
