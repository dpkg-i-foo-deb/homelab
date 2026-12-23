# Spec Delta

## MODIFIED Requirements

### Requirement: Dedicated parallel uplink bridges preserve production networks
Each site SHALL provision a dedicated, non-overlapping uplink bridge (`ovn-uplink`) with DHCPv4 disabled, `ipv4.ovn.ranges`, and `ipv4.routes` covering its OVN subnets (`ovn-smoke` and the recycled `management` subnet) rather than attaching OVN routers to existing legacy bridges. Because Incus installs `ipv4.routes` on managed `type = "bridge"` uplinks as `scope link` entries (without `via <router-ip>`), OVN container IPs remain isolated from direct inbound access from legacy bridges and the host LAN unless explicitly exposed via `incus_network_forward` or peered on OVN.

#### Scenario: Non-overlapping parallel uplink allocation
- **WHEN** `ovn-uplink` is updated during the `management` cutover in both environments
- **THEN** `co-axm1` uses `10.240.0.1/24` (`ipv4.nat = true`, `ipv4.dhcp = false`, `ipv4.ovn.ranges = "10.240.0.10-10.240.0.250"`, `ipv4.routes = "10.242.1.0/24,10.0.1.0/24"`) and `de-fsn1` uses `10.241.0.1/24` (`ipv4.nat = true`, `ipv4.dhcp = false`, `ipv4.ovn.ranges = "10.241.0.10-10.241.0.250"`, `ipv4.routes = "10.242.2.0/24,10.0.251.0/24"`), leaving all other legacy bridges untouched

#### Scenario: Bridged uplink preserves pure-VPC isolation for OVN container IPs
- **WHEN** an unmigrated legacy bridge or host LAN tries to connect directly to an OVN container IP (`10.0.1.x` or `10.0.251.x`) without an `incus_network_forward` or local OVN peer
- **THEN** direct inbound routing is isolated by design, while outbound traffic from OVN containers SNATs via `ovn-uplink` and cross-site OVN-to-OVN traffic traverses OVN-IC with native source IPs
