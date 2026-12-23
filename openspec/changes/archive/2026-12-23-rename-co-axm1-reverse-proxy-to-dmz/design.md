# Design

## Context

Repository audit (`main` at `9d6242b`) confirmed every active reference to `co-axm1`'s `reverse_proxy` network:

- **Network definition:** `infra/environments/cube-server/networks/reverse-proxy.tofu` (`name = "reverse_proxy"`, `type = "ovn"`, `ipv4.address = "10.0.5.1/24"`, `ipv4.nat = true`, `ipv6.address = "none"`, `bridge.mtu = "1360"`, `dns.nameservers = "10.0.2.5"`).
- **Network output & module wiring:** `infra/environments/cube-server/networks/outputs.tofu` (`output "reverse_proxy"`), `infra/environments/cube-server/system-containers.tofu` (`reverse_proxy_net = module.networks.reverse_proxy`), `infra/environments/cube-server/system-containers/variables.tofu` (`variable "reverse_proxy_net"`).
- **Container NIC:** `infra/environments/cube-server/system-containers/reverse-proxy.tofu` (`incus_instance.reverse_proxy`, instance name `reverse-proxy`, `eth0` on `var.reverse_proxy_net.name`, `ipv4.address = "10.0.5.10"`).
- **Local peerings (4 bidirectional pairs = 8 resources in `cube-server/ovn.tofu`):**
  1. `management` ↔ `reverse_proxy` (`reverse_proxy_to_management`, `management_to_reverse_proxy`)
  2. `monitoring` ↔ `reverse_proxy` (`monitoring_to_reverse_proxy`, `reverse_proxy_to_monitoring`)
  3. `dns` ↔ `reverse_proxy` (`dns_to_reverse_proxy`, `reverse_proxy_to_dns`)
  4. `trusted` ↔ `reverse_proxy` (`trusted_to_reverse_proxy`, `reverse_proxy_to_trusted`)
- **Cross-site peering (both `ovn.tofu` files):**
  - `cube-server/ovn.tofu`: `incus_network_peer.reverse_proxy_edge_remote` (`name = "edge-proxy"`, `target_integration = incus_network_integration.ovn_ic_peer.name`).
  - `vps-hetzner/ovn.tofu`: `incus_network_peer.dmz_edge_remote` (`name = "edge-proxy"`, `target_integration = incus_network_integration.ovn_ic_peer.name`).
  - **Important:** `incus_network_integration.ovn_ic_peer` is still used by 4 other cross-name peers (`dns-mgmt`, `monitoring-mgmt`, `torrent-mgmt`, `untrusted-mgmt`), so it **MUST NOT** be deleted in this change.
- **Chained LAN forward (`cube-server/ovn.tofu`):**
  - Inner: `incus_network_forward.reverse_proxy_lan` (`listen_address = "10.240.0.242"` on `reverse_proxy`, `80`/`443` TCP+UDP → `10.0.5.10`).
  - Outer: `incus_network_forward.ovn_uplink_dns_home` (`listen_address = "192.168.8.10"` on `ovn-uplink`, `53` → `10.240.0.240`, `80`/`443` → `10.240.0.242`, `depends_on` includes `reverse_proxy_lan`).
- **Uplink route (`cube-server/networks/ovn-uplink.tofu`):** already includes `10.0.5.0/24` in `ipv4.routes` — no edit needed.
- **Ansible:** zero references to the network name `reverse_proxy` (only container/group names `reverse_proxy_servers`, `reverse-proxy`, and variable `blocky_reverse_proxy_target`, which stay untouched).
- **Documentation (`README.md`):** mentions `reverse_proxy` and `edge-proxy` in Diagrams 1, 2, 3 and in the Networks, Containers, and Forwards tables.

## Decisions

### Decision 1: Brief planned cutover preserving `10.0.5.0/24` (vs. temporary second subnet)
- **Why not a parallel network with the same CIDR?** Incus rejects creating two OVN networks with overlapping `10.0.5.1/24` behind the same `ovn-uplink`.
- **Why not allocate a temporary subnet (e.g. `10.0.6.0/24`)?** Only **one** container (`reverse-proxy`) lives on `reverse_proxy`, and allocating a new permanent subnet would cascade into `hosts.yaml`, `dns-lab`, Prometheus, Caddy, and `ovn-uplink`'s `ipv4.routes` — outside the scope of a rename.
- **Chosen approach:** Brief planned cutover (~30–60s outage strictly for `co-axm1-proxy` HTTP/HTTPS):
  1. Keep `incus_network_forward.ovn_uplink_dns_home` (`192.168.8.10`) untouched so home LAN DNS (`53`) stays live.
  2. Stop `reverse-proxy` and detach `eth0`, remove the `reverse_proxy` forward (`10.240.0.242`), remove the 8 local peers + `edge-proxy` remote peer on both sites, and delete `reverse_proxy`.
  3. Create `dmz` (`10.0.5.1/24`, identical config: `ovn-uplink`, `ipv4.nat = true`, `ipv6.address = "none"`, `bridge.mtu = "1360"`, `dns.nameservers = "10.0.2.5"`).
  4. Recreate the 4 local peering pairs (`management`, `monitoring`, `dns`, `trusted` ↔ `dmz` using `dmz-peer`), recreate the inner forward `10.240.0.242` on `dmz` (`dmz_lan`), and create standard `ovn-ic` remote peers (`name = "ovn-ic-peer"`, `target_integration = incus_network_integration.ovn_ic.name`) on both `co-axm1` `dmz` and `de-fsn1` `dmz`.
  5. Reattach `reverse-proxy`'s `eth0` to `dmz` (`ipv4.address = "10.0.5.10"`, `security.ipv4_filtering = true`, `security.ipv6_filtering = true`, `security.mac_filtering = true`) and start `reverse-proxy`.
  6. Update OpenTofu state/config cleanly on `co-axm1-bastion` (via `tofu apply` targeted in ordered phases or coordinated live cutover + `tofu state` reconciliation / `tofu plan` returning `No changes`).

### Decision 2: Move `edge-proxy` onto standard `ovn-ic` integration (keep `ovn-ic-peer` integration)
- With both networks named `dmz`, `incus_network_integration.ovn_ic` automatically joins them on the matching-name transit switch (`dmz` ↔ `dmz`), removing one custom exception from `ovn-ic-peer`.
- **Critical safety note on cross-site return routes:** Previously, `edge-proxy` also carried return routes for `co-axm1` `reverse_proxy` to reach remote `management`/`trusted` via `de-fsn1` `dmz`. Standard `ovn-ic` `dmz` ↔ `dmz` provides the exact same transit hop between `co-axm1` `dmz` and `de-fsn1` `dmz`, which must be explicitly verified in Phase 3 (`ping` / `curl` between `co-axm1-proxy`, `de-fsn1-proxy`, `de-fsn1-remote`, and `co-axm1-ci`/`co-axm1-mon`/`co-axm1-media`).
- Keep `incus_network_integration.ovn_ic_peer` because `dns-mgmt`, `monitoring-mgmt`, `torrent-mgmt`, and `untrusted-mgmt` still require it until cross-name networks are renamed or redesigned.

### Decision 3: Preserve `reverse_proxy_lan` → `dmz_lan` cleanly without touching `ovn_uplink_dns_home`
- On `cube-server/ovn.tofu`, rename `incus_network_forward.reverse_proxy_lan` to `incus_network_forward.dmz_lan` (pointing to `module.networks.dmz.name`, same `listen_address = "10.240.0.242"`, same 4 port entries).
- Update `incus_network_forward.ovn_uplink_dns_home`'s `depends_on` list to reference `incus_network_forward.dmz_lan` instead of `incus_network_forward.reverse_proxy_lan`. This does **not** alter `192.168.8.10`'s port mappings or disrupt port `53` DNS forwarding.

## Risks & Mitigations

| Risk | Mitigation |
| --- | --- |
| Home LAN DNS (`192.168.8.10:53`) drops during cutover | Never delete or recreate `ovn_uplink_dns_home` (`192.168.8.10`); only swap the inner `10.240.0.242` forward. |
| `reverse-proxy` fails to reattach or loses `security.*` flags | Reattach with exact properties (`network=dmz`, `ipv4.address=10.0.5.10`, `security.ipv4_filtering=true`, `security.ipv6_filtering=true`, `security.mac_filtering=true`) and verify with `incus config device show reverse-proxy`. |
| `ovn-ic` `dmz` ↔ `dmz` fails to learn routes across `wg-ovn` | Check `incus network peer list dmz` (`CONNECTED` on both sites) and `ovn-nbctl lr-route-list` for `10.0.253.0/24` on `co-axm1` and `10.0.5.0/24` on `de-fsn1`. Keep exact rollback commands ready in `tasks.md`. |
| OpenTofu drift after live cutover | Run `tofu plan` on `co-axm1-bastion` in both `cube-server` and `vps-hetzner` until both report `No changes`. |
| `tofu` destroys `reverse-proxy` instead of updating its NIC | Never allow `tofu plan` to show `incus_instance.reverse_proxy` replacement; if it does, stop and reconcile cleanly with `tofu state`. |
| `README.md` drifts from live architecture | Update Mermaid diagrams 1–3 and reference tables in `README.md` in the same PR. |
