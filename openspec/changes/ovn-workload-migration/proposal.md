# Proposal

## Why

The `wg-ovn` underlay, multi-region OVN-IC fabric (`co-axm1` ↔ `de-fsn1`), and isolated `ovn-smoke` network are live and verified at full `1360`-byte unfragmented MTU with zero packet loss. Replacing the existing `management` bridges (`10.0.1.0/24` on `co-axm1`, `10.0.251.0/24` on `de-fsn1`) directly with `type = "ovn"` networks—recycling the exact same CIDRs, container IPs, ACLs, inventory, and reverse-proxy templates—avoids duplicate management networks and IP churn while proving real workload cutover and hypervisor-reboot recovery during a brief planned window.

## What Changes

- **Switch `cube-server/providers.tofu` out-of-band FIRST**: Update the Incus remote address from `https://10.0.1.1:8443` to `https://192.168.8.10:8443` (and confirm Incus listens on `192.168.8.10:8443`), because `10.0.1.1` moves off the hypervisor kernel into OVN's logical router once the legacy bridge is replaced.
- **Move legacy cross-site routing off `vpn-gateway` `eth3`**: Drop `eth3` (`10.0.1.20` / `10.0.251.20`) from both `vpn-gateway` containers and route unmigrated remote legacy subnets via hypervisor host routes pointing at `vpn-gateway`'s existing `transit` interface (`10.0.6.20` on `co-axm1`, `10.0.252.20` on `de-fsn1`). Cross-site `10.0.1.0/24 ↔ 10.0.251.0/24` traffic flows natively over OVN-IC instead.
- **Recycle `management` (`type = "bridge"` → `type = "ovn"`) on both sites** during a brief planned maintenance window (since `type` is immutable and overlapping CIDRs cannot coexist):
  - Expand `ovn-uplink` `ipv4.routes` (`10.242.1.0/24,10.0.1.0/24` on `co-axm1`; `10.242.2.0/24,10.0.251.0/24` on `de-fsn1`) right after detaching and deleting the legacy `management` bridge.
  - Create `incus_network.management` (`type = "ovn"`, `network = module.networks.ovn_uplink.name`, `ipv4.nat = true`, `bridge.mtu = "1360"`, `ipv6.address = "none"`, `10.0.1.1/24` with `dns.nameservers = "10.0.2.5"` on `co-axm1`; `10.0.251.1/24` on `de-fsn1`), peered via `incus_network_peer` (`name = "ovn-ic-peer"`, `type = "remote"`, `target_integration = "ovn-ic"`) so OVN-IC creates `ts-incus-ovn-ic-default-management`.
- **Fix `ipv4.nat = true` on `ovn-smoke` (and `management`)**: Incus's `pstrt.ovn-uplink` masquerades only the uplink subnet (`10.240.0.0/24` / `10.241.0.0/24`), not `ipv4.routes`. Enabling `ipv4.nat = true` on OVN networks restores internet egress (verified `HTTP/2 200` on `ovn-test-co`) while preserving native source IPs on cross-site OVN-IC traffic (verified via `ovn-sbctl lflow-list` + `tcpdump`). Keep `ipv4.routes` on `ovn-uplink` for inbound routing from legacy bridges (`reverse-proxy` → Termix/Woodpecker).
- **Keep `ovn-smoke` and its test containers (`ovn-test-co`, `ovn-test-de`)** intact for debugging and later cleanup.
- **Enforce pre-cutover gates** learned from `add-parallel-ovn-networks` and `roles/ovn_ic`: verify `ovn_ic.yml --tags verify` (`system-id.conf` and `Encap` ownership), keep `incus_server.ovn` omitted, and verify `ovn-uplink` NAT covers `ipv4.routes` (using `ovn-smoke` before destroying the legacy `management` bridge).
- **Remove `security.port_isolation`** from `de-fsn1-mon` (`monitoring.tofu`) and `de-fsn1-remote` (`remote.tofu`) because it is a `nic_bridged`-only option; keep `security.mac_filtering`, `security.ipv4_filtering`, and `security.ipv6_filtering`, and defer distributed OVN ACL micro-segmentation to a follow-up change.
- **Reattach and reboot the four management containers** with their **exact existing IPs** (`de-fsn1-mon` `10.0.251.11`, `de-fsn1-remote` `10.0.251.10`, `co-axm1-ci` `10.0.1.11`, `co-axm1-bastion` `10.0.1.10`), then perform staged **hypervisor reboot validation** (one site at a time).

## Capabilities

### New Capabilities
- `ovn-management-migration`: Direct cutover recycling the `management` bridges (`10.0.1.0/24` and `10.0.251.0/24`) onto peered `type = "ovn"` networks, including out-of-band Incus API cutover, `vpn-gateway` `eth3` decoupling, pre-cutover gates, `nic_ovn` NIC compatibility, and staged hypervisor reboot recovery verification.

### Modified Capabilities
- `incus-ovn-integration`: Extends the `ovn-uplink` `ipv4.routes` contract to carry additional non-NATed peered OVN networks (`management` alongside `ovn-smoke`) once the recycled CIDR is released by the legacy bridge.

## Impact

- **OpenTofu (`infra/environments/cube-server/` & `infra/environments/vps-hetzner/`)**:
  - `cube-server/providers.tofu` (`https://10.0.1.1:8443` → `https://192.168.8.10:8443`).
  - `networks/ovn-uplink.tofu` on both sites (`ipv4.routes` expanded during cutover).
  - `networks/management.tofu` on both sites (replaced with `type = "ovn"`, `ipv4.nat = false`, `bridge.mtu = "1360"`).
  - `ovn.tofu` on both sites (`incus_network_peer.management_remote`).
  - `vpn-gateway.tofu` on both sites (`eth3` removed; legacy cross-site routes moved to hypervisor host routes via `transit`).
  - `vps-hetzner/default/system-containers/monitoring.tofu` and `remote.tofu` (`security.port_isolation` removed).
- **Unchanged (zero IP churn)**: `ansible/inventory/production/hosts.yaml`, `cube-server/acls/management.tofu`, `termix.caddy.j2`, `woodpecker.caddy.j2`, `wg-ovn` (`51830/udp`), `ovn-smoke`, `ovn-test-co` / `ovn-test-de`, and all other workload networks.
- **Follow-up (out of scope here)**: Distributed OVN Network ACLs replacing `security.port_isolation` for container-to-container isolation.
