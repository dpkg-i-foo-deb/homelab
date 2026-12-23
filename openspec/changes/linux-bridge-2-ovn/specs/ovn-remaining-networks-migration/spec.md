# Spec Delta

## Purpose

Migrates the 10 remaining legacy Linux bridges (`untrusted`, `reverse_proxy`, `dmz`, `monitoring`, `dns`, `trusted`, `torrent`, and `transit` last) onto peered, MTU-safe `type = "ovn"` networks using their existing CIDRs and static IPs, removing unsupported bridge-only NIC options while deferring distributed Incus OVN Network ACLs to a follow-up change.

## ADDED Requirements

### Requirement: Ordered zero-destroy migration with transit strictly last
The remaining 10 legacy Linux bridges SHALL be migrated one phase at a time using zero-`tofu destroy` replacement (`detach NICs → incus network delete → tofu state rm → verify 0 to destroy → tofu apply`), in dependency order with `transit` (`10.0.6.0/24` on `co-axm1`, `10.0.252.0/24` on `de-fsn1`) migrated strictly last after all other workload networks pass verification.

#### Scenario: Workload networks migrate before transit
- **WHEN** `linux-bridge-2-ovn` is executed across both sites
- **THEN** `untrusted`, `reverse_proxy`/`dmz`, `monitoring`, `dns`, `trusted` (`de-fsn1` before `co-axm1`), and `torrent` are cut over and verified before `transit` is touched on either hypervisor, and every `tofu plan` confirms `0 to destroy` before applying

#### Scenario: Out-of-band execution protects operator access during trusted cutover
- **WHEN** `co-axm1` `trusted` (`10.0.0.0/24`, hosting `code-server` at `10.0.0.15`) is migrated
- **THEN** the cutover is executed from outside `code-server` with direct `192.168.8.10` SSH open, keeping hypervisor management independent of `trusted`

### Requirement: Recycled MTU-safe OVN network configuration with zero IP churn
Each migrated network SHALL reuse its existing name, CIDR, gateway IP, and container static IPs, and SHALL configure `type = "ovn"`, `network = incus_network.ovn_uplink.name`, `ipv4.nat = true`, `ipv6.address = "none"`, and `bridge.mtu = "1360"`, dropping legacy bridge-only `ipv4.dhcp.routes` entries.

#### Scenario: Existing service IPs and DNS references stay unchanged
- **WHEN** each migrated network is recreated as `type = "ovn"` and its containers reattach
- **THEN** `ansible/inventory/production/hosts.yaml` and container static IPs require no IP churn, every container NIC reports MTU `1360`, outbound HTTPS/APT succeeds via `ovn-uplink` NAT, and `co-axm1` networks continue resolving internal DNS via `10.0.2.5`

### Requirement: Explicit OVN peering replaces implicit bridge and DHCP routing
Same-site inter-network flows SHALL use `incus_network_peer` (`type = "local"`), and matching-name cross-site networks (`trusted`, `transit`, alongside existing `management` and `ovn-smoke`) SHALL use `incus_network_peer` (`type = "remote"`, `target_integration = "ovn-ic"`).

#### Scenario: Local peering restores reverse-proxy and management reachability
- **WHEN** `reverse_proxy` (`co-axm1`), `dmz` (`de-fsn1`), `monitoring`, `dns`, `trusted`, `torrent`, and `transit` are peered with their required same-site OVN networks (including `management` for `bastion`)
- **THEN** `co-axm1-proxy` reaches Woodpecker (`10.0.1.11:8000`), `de-fsn1-proxy` reaches Termix (`10.0.251.10:8080`), reverse proxies reach all local backends, and `co-axm1-bastion` manages all local containers natively without NAT or static host routes

#### Scenario: Matching-name remote peering exchanges cross-site routes via OVN-IC
- **WHEN** `trusted` (`10.0.0.0/24` ↔ `10.0.254.0/24`) and `transit` (`10.0.6.0/24` ↔ `10.0.252.0/24`) are peered remotely to `ovn-ic`
- **THEN** OVN-IC creates `ts-incus-ovn-ic-default-trusted` and `ts-incus-ovn-ic-default-transit`, exchanging routes automatically with native source IPs preserved at full `1360`-byte MTU

#### Scenario: Mismatched-name cross-site flows are resolved before cutover
- **WHEN** planning/executing `dmz` (`de-fsn1`) ↔ `reverse_proxy` / `monitoring` (`co-axm1`)
- **THEN** operators explicitly verify and apply a supported cross-site path (since default OVN-IC remote peering aligns matching network names) before dropping legacy `ipv4.dhcp.routes`

### Requirement: Remove unsupported bridge-only NIC options (ACLs deferred)
Every migrated workload container NIC SHALL remove `security.port_isolation` (unsupported on `nic_ovn`) and per-NIC `ipv6.address = "none"` (disabled at the OVN network level instead), while retaining `security.mac_filtering`, `security.ipv4_filtering`, and `security.ipv6_filtering`. Router NICs on `vpn-gateway` SHALL retain `security.mac_filtering` only.

#### Scenario: All 14 port_isolation and 9 per-NIC IPv6 flags are removed cleanly
- **WHEN** all remaining workload container `.tofu` definitions are applied on OVN networks
- **THEN** `security.port_isolation` is absent from all 14 NICs (9 `co-axm1`, 5 `de-fsn1`), per-NIC `ipv6.address = "none"` is absent from all 9 `co-axm1` NICs, and distributed Incus OVN Network ACLs remain deferred to a separate follow-up change

### Requirement: Public proxy device continuity and port preservation
Public-facing host port bindings on `de-fsn1-hv-01` (`80/tcp`, `80/udp`, `443/tcp`, `443/udp` for `reverse-proxy`, and `51820–51823/udp` for `vpn-gateway`) SHALL be migrated to chained native `incus_network_forward` resources (`ovn-uplink` `listen_address = 46.224.174.85` → OVN `listen_address` → container IP, preserving real client IPs on TCP and UDP with zero manual `nftables`) without changing or conflicting with existing host ports.

#### Scenario: Public ingress and WireGuard ports remain functional on OVN
- **WHEN** `de-fsn1` `dmz` (`reverse-proxy`) and `transit` (`vpn-gateway`) migrate onto OVN
- **THEN** HTTP/HTTPS ingress on `46.224.174.85:80/443` (TCP+UDP) and WireGuard listeners on `51820–51823/udp` remain reachable via chained native `incus_network_forward` resources persisted across reboots

### Requirement: Home LAN and legacy bridge DNS continuity on co-axm1
Moving `co-axm1` `dns` (`10.0.2.0/24`) onto OVN SHALL preserve uninterrupted DNS resolution for both the GL.iNet home router (`10.0.2.2#53` → `192.168.8.10#53`, LAN and VPN tunnels) and unmigrated legacy bridges referencing `10.0.2.5:53` (`trusted`, `torrent`, `transit`).

#### Scenario: GL.iNet router resolves home DNS via chained native network forwards
- **WHEN** `dns` is migrated onto OVN on `co-axm1-hv-01`
- **THEN** `incus_network_forward` on `ovn-uplink` (`192.168.8.10:53` → `10.240.0.240:53`) chained with `incus_network_forward` on `dns` (`10.240.0.240:53` → `10.0.2.2:53` TCP+UDP) serves LAN DNS queries persistently without custom `nftables` or exposing the rest of `10.0.2.0/24`

#### Scenario: Unmigrated legacy bridges keep resolving dns-homelab during Phases 4–7
- **WHEN** `dns` moves to OVN while `trusted`, `torrent`, and `transit` remain legacy bridges
- **THEN** a temporary `incus_network_forward` on `dns` (`10.240.0.241` → `10.0.2.5:53` TCP+UDP) serves legacy bridges (pointing `dns.nameservers` temporarily to `10.240.0.241` if needed) until those bridges migrate and peer locally with `dns`

### Requirement: End-to-end fleet and fabric verification after migration
After all remaining networks migrate onto OVN, both sites SHALL pass read-only fabric verification and full fleet connectivity checks.

#### Scenario: Full fleet reaches 20/20 on Ansible ping
- **WHEN** Phases 1–7 complete
- **THEN** `wireguard_underlay.yml --tags verify` and `ovn_ic.yml --tags verify` pass with zero errors, all container NICs show MTU `1360`, cross-site `ping -M do -s 1332` passes with `0%` loss, and `ansible all -m ping --ask-vault-pass` returns `SUCCESS` for all 20 inventory hosts
