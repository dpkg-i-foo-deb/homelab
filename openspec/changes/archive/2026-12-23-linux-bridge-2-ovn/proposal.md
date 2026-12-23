# Proposal

## Why

The `management` network migration (`ovn-workload-migration`, archived `2026-12-23`) proved that recycling existing Linux bridge CIDRs directly onto `type = "ovn"` networks behind bridged `ovn-uplink` (`ipv4.nat = true`, `bridge.mtu = "1360"`, `ipv6.address = "none"`, pure-VPC Option B isolation) works cleanly and survives full hypervisor reboots with zero packet loss. Ten legacy Linux bridges remain across `co-axm1` (7) and `de-fsn1` (3), leaving Woodpecker (`co-axm1-proxy → 10.0.1.11:8000`), Termix (`de-fsn1-proxy → 10.0.251.10:8080`), and 5 `de-fsn1` hosts unreachable from OVN `management` until the remaining networks move onto OVN and peer cleanly.

## What Changes

- **Migrate all 10 remaining legacy Linux bridges to `type = "ovn"`** recycling their exact existing CIDRs and container static IPs (zero IP churn in `hosts.yaml` or Caddy templates), using the proven zero-`tofu destroy` workflow (`detach NICs → incus network delete → tofu state rm → verify 0 to destroy → tofu apply`).
- **Enforce dependency-safe migration order, with `transit` strictly LAST**:
  1. `untrusted` (`co-axm1`, `10.0.8.0/24` — zero containers)
  2. `reverse_proxy` (`co-axm1`, `10.0.5.0/24`) & `dmz` (`de-fsn1`, `10.0.253.0/24`) — restores Woodpecker & Termix via local `incus_network_peer` to `management`
  3. `monitoring` (`co-axm1`, `10.0.7.0/24`)
  4. `dns` (`co-axm1`, `10.0.2.0/24`)
  5. `trusted` (`de-fsn1` `10.0.254.0/24` first, then `co-axm1` `10.0.0.0/24` outside `code-server`) — restores `de-fsn1-sec/km/vpn` and `co-axm1-code/media/reg` peering
  6. `torrent` (`co-axm1`, `10.0.4.0/24` — after reconciling pre-existing OpenTofu drift)
  7. `transit` (`de-fsn1` `10.0.252.0/24` first, then `co-axm1` `10.0.6.0/24`) — **strictly last**, once legacy cross-site WireGuard routing via `vpn-gateway` is retired
- **Keep pure-VPC isolation (Option B) and `ipv4.nat = true` on every OVN network** backed by bridged `ovn-uplink` (expanding `ovn-uplink` `ipv4.routes` as each CIDR moves off its legacy bridge). Do not modify `cube-server`'s `enp4s0`.
- **Replace legacy `ipv4.dhcp.routes` pushes with OVN peering** (`incus_network_peer` `type = "local"` for same-site service flows and `type = "remote"` via `ovn-ic` for matching-name cross-site networks). Flag mismatched-name cross-site flows (`de-fsn1` `dmz` ↔ `co-axm1` `reverse_proxy` / `monitoring`) for explicit resolution before cutover.
- **Remove `security.port_isolation` from all 14 remaining container NICs** (12 `.tofu` files: 9 NICs on `co-axm1`, 5 NICs on `de-fsn1`) because OVN does not support this `nic_bridged`-only option. Keep `security.mac_filtering`, `security.ipv4_filtering`, and `security.ipv6_filtering` on workload NICs (router NICs on `vpn-gateway` retain `mac_filtering` only). **Container-to-container micro-segmentation via distributed Incus OVN Network ACLs is explicitly deferred to a separate follow-up change.**
- **Remove per-NIC `ipv6.address = "none"` from all 9 remaining `co-axm1` container NICs** (7 `.tofu` files) and set `ipv6.address = "none"` on each OVN network instead (Incus rejects disabling IP allocation for only one protocol per OVN NIC).
- **Verify public-facing proxy devices** on `de-fsn1` (`reverse-proxy` `80`/`443` TCP+UDP and `vpn-gateway` `51820–51823/udp`) for `nic_ovn` compatibility (preserving existing host port bindings — no port changes or overlaps).

## Capabilities

### New Capabilities
- `ovn-remaining-networks-migration`: Ordered cutover of all 10 remaining legacy bridges (`untrusted`, `reverse_proxy`, `dmz`, `monitoring`, `dns`, `trusted`, `torrent`, and `transit` strictly last) onto peered, MTU-safe `type = "ovn"` networks, including `security.port_isolation` and per-NIC `ipv6.address = "none"` removal, `ipv4.dhcp.routes` retirement, public proxy device validation, and `20/20` Ansible recovery verification.

### Modified Capabilities
- `incus-ovn-integration`: Extends `ovn-uplink` `ipv4.routes` incrementally to cover all migrated OVN subnets across `co-axm1` and `de-fsn1` while preserving `type = "bridge"` `ovn-uplink` pure-VPC isolation and `ipv4.nat = true`.

## Impact

- **OpenTofu — `infra/environments/cube-server/`**:
  - `networks/`: `ovn-uplink.tofu`, `untrusted.tofu`, `reverse-proxy.tofu`, `monitoring.tofu`, `dns.tofu`, `trusted.tofu`, `torrent.tofu`, `transit.tofu`.
  - `ovn.tofu`: local `incus_network_peer` resources and remote OVN-IC peers (`trusted`, `transit`).
  - `system-containers/` (remove `security.port_isolation` and per-NIC `ipv6.address = "none"`): `reverse-proxy.tofu`, `monitoring.tofu`, `dns.tofu` (`dns-home`, `dns-vpn`, `dns-homelab`), `code.tofu`, `registry.tofu`, `streaming.tofu`, `torrent.tofu` (and reconcile `vpn-gateway.tofu` NICs per phase).
- **OpenTofu — `infra/environments/vps-hetzner/`**:
  - `networks/`: `ovn-uplink.tofu`, `dmz.tofu`, `trusted.tofu`, `transit.tofu`.
  - `ovn.tofu`: local `incus_network_peer` resources and remote OVN-IC peers (`trusted`, `transit`).
  - `default/system-containers/` (remove `security.port_isolation`): `reverse-proxy.tofu`, `dns.tofu`, `security.tofu`, `knowledge.tofu`, `vpn.tofu` (and reconcile `vpn-gateway.tofu` NICs per phase; validate `80`/`443` and `51820–51823/udp` proxy devices).
- **Unchanged (zero IP churn)**: `ansible/inventory/production/hosts.yaml`, Caddy site templates (unless a mismatched-name cross-site peering option requires adjustment), `wg-ovn` (`51830/udp`), `management`, `ovn-smoke`.
- **Out of scope (follow-up)**: Distributed Incus OVN Network ACLs replacing removed `security.port_isolation` flags, WireGuard client subnet (`10.0.200.0/22`) redesign, and cleanup of `ovn-test-co`/`ovn-test-de` (optional at end).
