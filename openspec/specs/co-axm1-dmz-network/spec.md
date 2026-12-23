# co-axm1-dmz-network Specification

## Purpose

Aligns `co-axm1` (`cube-server`) with the cross-site network naming scheme by renaming the `reverse_proxy` OVN network to `dmz` while preserving `10.0.5.0/24`, `10.0.5.10`, and `10.240.0.242`, migrating the cross-site edge peering from `ovn-ic-peer` (`edge-proxy`) onto the standard `ovn-ic` integration (`dmz` ↔ `dmz`), and keeping living architecture diagrams synchronized.

## Requirements

### Requirement: co-axm1 edge reverse-proxy network is named dmz and preserves existing addressing
`co-axm1` SHALL define its edge reverse-proxy OVN network as `dmz` (matching `de-fsn1`), keeping `ipv4.address = "10.0.5.1/24"`, `ipv4.nat = true`, `ipv6.address = "none"`, `bridge.mtu = "1360"`, `dns.nameservers = "10.0.2.5"`, `ovn-uplink` membership, and `co-axm1-proxy`'s static IP `10.0.5.10` unchanged.

#### Scenario: Zero-reinstall cutover reattaches reverse-proxy to dmz
- **WHEN** `reverse_proxy` is replaced with `dmz` on `co-axm1`
- **THEN** `reverse-proxy` is NOT reinstalled or destroyed, its `eth0` attaches to `dmz` with `ipv4.address = "10.0.5.10"` and `security.ipv4_filtering = true`, `security.ipv6_filtering = true`, `security.mac_filtering = true`, and its storage volume `reverse_proxy_data` remains intact

#### Scenario: Outer LAN DNS forward stays undisturbed during network replacement
- **WHEN** `reverse_proxy` and its inner `10.240.0.242` forward are replaced on `co-axm1`
- **THEN** `incus_network_forward.ovn_uplink_dns_home` (`192.168.8.10` on `ovn-uplink`) is NOT destroyed or recreated, keeping port `53` home LAN DNS online throughout the cutover

### Requirement: Cross-site edge peering uses standard ovn-ic while retaining ovn-ic-peer for other networks
Because both sites now name their edge network `dmz`, the cross-site peering between `co-axm1` `dmz` and `de-fsn1` `dmz` SHALL use the standard `ovn-ic` integration (`name = "ovn-ic-peer"`, `target_integration = incus_network_integration.ovn_ic.name`).

#### Scenario: Both dmz networks peer over standard ovn-ic and exchange routes
- **WHEN** the `edge-proxy` peer on `ovn-ic-peer` is replaced on both `co-axm1` and `de-fsn1`
- **THEN** `incus network peer list dmz` reports the `ovn-ic` peering as connected on both sites, `co-axm1` learns `10.0.253.0/24` and `de-fsn1` learns `10.0.5.0/24`, and bidirectional connectivity works between `co-axm1-proxy` (`10.0.5.10`), `de-fsn1-proxy` (`10.0.253.10`), and `de-fsn1-remote` (`10.0.251.10`)

#### Scenario: ovn-ic-peer integration remains intact for remaining cross-name networks
- **WHEN** `edge-proxy` is retired from both `ovn.tofu` files
- **THEN** `incus_network_integration.ovn_ic_peer` and its four active peers (`dns-mgmt`, `monitoring-mgmt`, `torrent-mgmt`, `untrusted-mgmt`) remain present and healthy

### Requirement: Local peerings on co-axm1 reference dmz consistently
All local peering pairs on `co-axm1` that previously linked `management`, `monitoring`, `dns`, and `trusted` to `reverse_proxy` (`reverse-proxy-peer`) SHALL link to `dmz` (`dmz-peer`).

#### Scenario: Internal service paths recover after peering recreation
- **WHEN** the 4 bidirectional local peering pairs are recreated for `dmz`
- **THEN** `co-axm1-proxy` (`10.0.5.10`) reaches `co-axm1-ci` (`10.0.1.11`), `co-axm1-mon` (`10.0.7.10`), `co-axm1-dns-lab` (`10.0.2.5`), `co-axm1-media` (`10.0.0.13`), `co-axm1-reg` (`10.0.0.14`), and `co-axm1-code` (`10.0.0.15`), and `de-fsn1-remote` (`Termix`) continues reaching `co-axm1-proxy`

### Requirement: Documentation and diagrams reflect the renamed dmz network
`README.md` Mermaid diagrams and reference tables SHALL be updated in the same change to replace `co-axm1` `reverse_proxy` and `edge-proxy` with `dmz` and `ovn-ic: dmz`.

#### Scenario: No stale co-axm1 reverse_proxy network references remain in README.md
- **WHEN** `rename-co-axm1-reverse-proxy-to-dmz` is applied
- **THEN** Diagrams 1, 2, and 3 and the Networks, Containers, and Forwards tables in `README.md` depict `co-axm1` `dmz` (`10.0.5.0/24`) peered with `de-fsn1` `dmz` (`10.0.253.0/24`) over `ovn-ic: dmz`
