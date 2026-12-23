# ovn-remaining-networks-migration Specification

## Purpose

Records the completed zero-destroy migration of all remaining legacy Linux workload bridges (`untrusted`, `reverse_proxy`, `dmz`, `monitoring`, `dns`, `trusted`, and `torrent`) onto peered, MTU-safe `type = "ovn"` networks using their existing CIDRs and static IPs, the retirement of both `transit` bridges, both `vpn-gateway` containers, and legacy `cube-server/acls/`, and the native chained `incus_network_forward` ingress rules that keep public HTTP/HTTPS and home LAN DNS online without custom `nftables`.

## Requirements

### Requirement: Ordered zero-destroy migration with transit retired last
The remaining legacy Linux workload bridges SHALL be migrated one phase at a time using zero-`tofu destroy` replacement (`detach NICs → incus network delete → tofu state rm → verify 0 to destroy → tofu apply`), in dependency order, with `transit` (`10.0.6.0/24` on `co-axm1`, `10.0.252.0/24` on `de-fsn1`) and both `vpn-gateway` containers retired strictly last after all other workload networks pass verification.

#### Scenario: Workload networks migrate before transit retirement
- **WHEN** `linux-bridge-2-ovn` is executed across both sites
- **THEN** `untrusted`, `dmz`/`reverse_proxy`, `monitoring`, `dns`, `trusted` (`de-fsn1` before `co-axm1`), and `torrent` are cut over and verified before `transit` and both `vpn-gateway` containers are deleted on either hypervisor, and every network cutover confirms `0 to destroy` before applying

#### Scenario: Out-of-band execution protects operator access during trusted cutover
- **WHEN** `co-axm1` `trusted` (`10.0.0.0/24`, hosting `code-server` at `10.0.0.15`) is migrated
- **THEN** the cutover is executed from outside `code-server` with direct `192.168.8.10` SSH open, keeping hypervisor management independent of `trusted`

#### Scenario: Legacy transit and vpn-gateway stacks retired cleanly
- **WHEN** Phases 1–6 pass verification on both sites
- **THEN** both `vpn-gateway` instances, both `transit` bridges, the `51820–51823/udp` host proxy bindings, the `vpn_gateways` inventory entries, and the unused legacy `cube-server/acls/` module are removed cleanly, leaving Headscale (`vpn` on `trusted`) intact and deferring a fresh rescue WireGuard VPN to a future change

### Requirement: Recycled MTU-safe OVN network configuration with zero IP churn
Each migrated network SHALL reuse its existing name, CIDR, gateway IP, and container static IPs, and SHALL configure `type = "ovn"`, `network = incus_network.ovn_uplink.name`, `ipv4.nat = true`, `ipv6.address = "none"`, and `bridge.mtu = "1360"`, dropping legacy bridge-only `ipv4.dhcp.routes` entries.

#### Scenario: Existing service IPs and DNS references stay unchanged
- **WHEN** each migrated network is recreated as `type = "ovn"` and its containers reattach
- **THEN** active hosts in `ansible/inventory/production/hosts.yaml` and container static IPs require no IP churn, every container NIC reports MTU `1360`, outbound HTTPS/APT succeeds via `ovn-uplink` NAT, and `co-axm1` networks resolve internal DNS via `10.0.2.5`

### Requirement: Explicit OVN peering replaces implicit bridge and DHCP routing
Same-site inter-network flows SHALL use mutual `incus_network_peer` (`type = "local"`), matching-name cross-site networks (`trusted`, alongside `management` and `ovn-smoke`) SHALL use `incus_network_peer` (`type = "remote"`, `target_integration = "ovn-ic"`), and mismatched-name cross-site flows requiring return routes SHALL use dedicated point-to-point `incus_network_peer` resources targeting `ovn-ic-peer` (`ovn.transit.pattern = "ts-incus-{{ integrationName }}-{{ projectName }}-{{ peerName }}"`).

#### Scenario: Local peering restores reverse-proxy and management reachability
- **WHEN** `reverse_proxy` (`co-axm1`), `dmz` (`de-fsn1`), `monitoring`, `dns`, `trusted`, `torrent`, and `untrusted` are peered locally with their required same-site OVN networks (including `management`)
- **THEN** `co-axm1-proxy` reaches Woodpecker (`10.0.1.11:8000`), `de-fsn1-proxy` reaches Termix (`10.0.251.10:8080`), reverse proxies reach local backends, and `co-axm1-bastion` manages local containers natively without NAT or static host routes

#### Scenario: Matching-name remote peering exchanges cross-site routes via OVN-IC
- **WHEN** `trusted` (`10.0.0.0/24` ↔ `10.0.254.0/24`) is peered remotely to `ovn-ic`
- **THEN** OVN-IC creates `ts-incus-ovn-ic-default-trusted`, exchanging routes automatically with native source IPs preserved at full `1360`-byte MTU

#### Scenario: Point-to-point remote peering supplies return routes for mismatched-name networks
- **WHEN** `de-fsn1` `dmz` (`10.0.253.0/24`) ↔ `co-axm1` `reverse_proxy` (`10.0.5.0/24`) and `de-fsn1` `management` (`10.0.251.0/24`) ↔ `co-axm1` `dns`/`monitoring`/`torrent`/`untrusted` peer via `ovn-ic-peer` using distinct `peerName` values (`edge-proxy`, `dns-mgmt`, `monitoring-mgmt`, `torrent-mgmt`, `untrusted-mgmt`)
- **THEN** each spoke remains isolated from other spokes while gaining full cross-site return routing so both `co-axm1-bastion` (Ansible) and `de-fsn1-remote` (Termix) reach every live host across both sites

### Requirement: Remove unsupported bridge-only NIC options (ACLs deferred)
Every migrated workload container NIC SHALL remove `security.port_isolation` (unsupported on `nic_ovn`) and per-NIC `ipv6.address = "none"` (disabled at the OVN network level instead), while retaining `security.mac_filtering`, `security.ipv4_filtering`, and `security.ipv6_filtering`.

#### Scenario: All port_isolation and per-NIC IPv6 flags are removed cleanly
- **WHEN** all workload container `.tofu` definitions are applied on OVN networks
- **THEN** `rg -n 'security\.port_isolation' infra/` and `rg -n '"ipv6\.address"' infra/environments/*/system-containers/ infra/environments/*/default/system-containers/` return zero matches, and distributed Incus OVN Network ACLs remain deferred to a separate follow-up change

### Requirement: Public ingress continuity via chained native network forwards
Public-facing HTTP/HTTPS ingress on `de-fsn1-hv-01` (`80/tcp`, `80/udp`, `443/tcp`, `443/udp`) SHALL use chained native `incus_network_forward` resources (`ovn-uplink` `46.224.174.85` → `dmz` `10.241.0.240` → `10.0.253.10`) with zero manual `nftables` rules.

#### Scenario: Public HTTP/HTTPS remains reachable and persistent on OVN
- **WHEN** `de-fsn1` `dmz` (`reverse-proxy`) runs on OVN and any temporary `inet ovn_ingress` `nftables` table is removed
- **THEN** HTTP/HTTPS ingress on `46.224.174.85:80/443` (TCP+UDP) stays reachable across reboots and serves external clients (such as `https://termix.baremetalcloud.org`) with real client IPs preserved

### Requirement: Home LAN DNS continuity on co-axm1 without DNS reflection loops
Moving `co-axm1` `dns` (`10.0.2.0/24`) onto OVN SHALL preserve uninterrupted DNS resolution for the GL.iNet home router (`192.168.8.10#53`) without weakening its `force_homelab_dns` interception rule or relying on custom `nftables`.

#### Scenario: GL.iNet router resolves home DNS via chained native network forwards and DoH upstreams
- **WHEN** `dns` runs on OVN on `co-axm1-hv-01`
- **THEN** `incus_network_forward` on `ovn-uplink` (`192.168.8.10:53` → `10.240.0.240:53`) chained with `incus_network_forward` on `dns` (`10.240.0.240:53` → `10.0.2.2:53` TCP+UDP) persists across reboots, Blocky uses literal-IP DoH upstreams (`https://1.1.1.1/dns-query`, `https://8.8.8.8/dns-query`) so NATed queries never loop into `force_homelab_dns`, and the temporary `dns_homelab_legacy` (`10.240.0.241`) forward is removed once no legacy bridges remain

### Requirement: End-to-end fleet and fabric verification after migration
After all remaining networks migrate onto OVN and legacy `transit`/`vpn-gateway` resources retire, both sites SHALL pass read-only fabric verification and full active-fleet connectivity checks.

#### Scenario: Active fleet reaches 18/18 on Ansible ping and Termix
- **WHEN** Phases 1–7 and `ovn-ic-peer` peering complete
- **THEN** `wireguard_underlay.yml --tags verify` and `ovn_ic.yml --tags verify` pass with zero errors, cross-site `ping -M do -s 1332` passes with `0%` loss, `ansible all -m ping --ask-vault-pass` returns `SUCCESS` for all 18 active inventory hosts, and Termix reaches all live hosts across both sites
