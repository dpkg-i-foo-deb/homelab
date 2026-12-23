# Spec Delta

## MODIFIED Requirements

### Requirement: Dedicated parallel uplink bridges preserve production networks
Each site SHALL provision a dedicated, non-overlapping uplink bridge (`ovn-uplink`) with DHCPv4 disabled, `ipv4.ovn.ranges`, and `ipv4.routes` covering all of its migrated OVN subnets rather than attaching OVN routers to existing legacy bridges. Because Incus installs `ipv4.routes` on managed `type = "bridge"` uplinks as `scope link` entries (without `via <router-ip>`), OVN container IPs remain isolated from direct inbound access from legacy bridges and the host LAN unless explicitly exposed via `incus_network_forward` or peered on OVN.

#### Scenario: Non-overlapping parallel uplink allocation
- **WHEN** all remaining legacy bridges are migrated onto OVN in both environments
- **THEN** `co-axm1` uses `10.240.0.1/24` (`ipv4.nat = true`, `ipv4.dhcp = false`, `ipv4.ovn.ranges = "10.240.0.10-10.240.0.250"`, `ipv4.routes = "10.242.1.0/24,10.0.1.0/24,10.0.8.0/24,10.0.5.0/24,10.0.7.0/24,10.0.2.0/24,10.0.0.0/24,10.0.4.0/24,10.0.6.0/24"`) and `de-fsn1` uses `10.241.0.1/24` (`ipv4.nat = true`, `ipv4.dhcp = false`, `ipv4.ovn.ranges = "10.241.0.10-10.241.0.250"`, `ipv4.routes = "10.242.2.0/24,10.0.251.0/24,10.0.253.0/24,10.0.254.0/24,10.0.252.0/24"`), with each CIDR added incrementally only after its legacy bridge is deleted

#### Scenario: Bridged uplink preserves pure-VPC isolation for OVN container IPs
- **WHEN** the host LAN or any unmigrated legacy bridge tries to connect directly to an OVN container IP without an `incus_network_forward` or local OVN peer
- **THEN** direct inbound routing is isolated by design, while outbound traffic from OVN containers SNATs via `ovn-uplink` and cross-site OVN-to-OVN traffic traverses OVN-IC with native source IPs
