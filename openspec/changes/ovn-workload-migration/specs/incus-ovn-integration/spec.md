# Spec Delta

## MODIFIED Requirements

### Requirement: Dedicated parallel uplink bridges preserve production networks
Each site SHALL provision a dedicated, non-overlapping uplink bridge (`ovn-uplink`) with DHCPv4 disabled, `ipv4.ovn.ranges`, and `ipv4.routes` covering its OVN subnets (`ovn-smoke` and the recycled `management` subnet) rather than attaching OVN routers to existing legacy bridges.

#### Scenario: Non-overlapping parallel uplink allocation
- **WHEN** `ovn-uplink` is updated during the `management` cutover in both environments
- **THEN** `co-axm1` uses `10.240.0.1/24` (`ipv4.nat = true`, `ipv4.dhcp = false`, `ipv4.ovn.ranges = "10.240.0.10-10.240.0.250"`, `ipv4.routes = "10.242.1.0/24,10.0.1.0/24"`) and `de-fsn1` uses `10.241.0.1/24` (`ipv4.nat = true`, `ipv4.dhcp = false`, `ipv4.ovn.ranges = "10.241.0.10-10.241.0.250"`, `ipv4.routes = "10.242.2.0/24,10.0.251.0/24"`), leaving all other legacy bridges untouched
