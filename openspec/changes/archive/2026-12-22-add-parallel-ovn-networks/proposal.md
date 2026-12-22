# Proposal

## Why

The `wg-ovn` WireGuard underlay and multi-region OVN-IC fabric (`co-axm1` ↔ `de-fsn1`) are live and verified, but Incus does not yet know about OVN or OVN-IC. Wiring both Incus deployments into OVN-IC through OpenTofu (`lxc/incus` `1.2.1`)—strictly in parallel with zero changes to existing production bridges (`management`, `trusted`, etc.) or containers—proves end-to-end cross-site SDN connectivity safely before migrating any real homelab network.

## What Changes

- Bump all `lxc/incus` provider pins across `infra/` from `1.0.2` to `1.2.1` to align environments and submodules.
- Rely on Incus's built-in default for `network.ovn.northbound_connection` (`unix:/run/ovn/ovnnb_db.sock`) rather than declaring `incus_server.ovn` (Incus omits default-valued keys from API responses, triggering a provider inconsistent-result error).
- Register the global OVN-IC integration on both sites using `incus_network_integration` (`name = "ovn-ic"`, `type = "ovn"`, pointing strictly to `tcp:10.250.0.1:6645` and `tcp:10.250.0.1:6646` inside `wg-ovn`).
- Create a brand-new, isolated **parallel uplink bridge** (`ovn-uplink`) on each site with dedicated non-overlapping subnets, `ipv4.dhcp = false`, `ipv4.ovn.ranges`, and `ipv4.routes` (`10.240.0.1/24` with `10.242.1.0/24` on `co-axm1`, `10.241.0.1/24` with `10.242.2.0/24` on `de-fsn1`) so existing production bridges are never modified.
- Create one isolated parallel **`ovn-smoke`** network (`type = "ovn"`, `network = module.networks.ovn_uplink.name`, `ipv4.nat = false`, **`bridge.mtu = "1360"`**) on each site with non-overlapping subnets (`10.242.1.1/24` on `co-axm1`, `10.242.2.1/24` on `de-fsn1`) and peer them via `incus_network_peer` (`name = "ovn-ic-peer"`, `type = "remote"`, `target_integration = incus_network_integration.ovn_ic.name`).
- Add matching names (`ovn-ic`, project `default`, network `ovn-smoke`) on both sites so Incus's default `ovn.transit.pattern` (`ts-incus-{{ integrationName }}-{{ projectName }}-{{ networkName }}`) automatically generates the shared OVN-IC Transit Switch.
- Do **not** interconnect, modify, or migrate `management`, `trusted`, `dns`, `monitoring`, `reverse-proxy`, `dmz`, `transit`, `torrent`, or `untrusted` networks or any running workload container.

## Capabilities

### New Capabilities
- `incus-ovn-integration`: Declarative OpenTofu integration between independent Incus deployments and OVN-IC (`incus_network_integration`, dedicated parallel uplink bridges, MTU-safe `type = "ovn"` networks, and matched remote peering over `wg-ovn`) with zero modification to legacy bridges or workloads.

### Modified Capabilities
<!-- None — this change layers Incus OVN resources cleanly on top of the verified ovn-ic-fabric capability. -->

## Impact

- **OpenTofu (`infra/environments/cube-server/` & `infra/environments/vps-hetzner/`)**:
  - All `providers.tofu` files updated from `lxc/incus` `1.0.2` to `1.2.1`.
  - New `ovn.tofu` per environment declaring `incus_network_integration`, `incus_network.ovn_smoke`, and `incus_network_peer` (`type = "remote"`).
  - New `networks/ovn-uplink.tofu` per environment (plus outputs in `networks/outputs.tofu`).
- **Validation boundary**: OpenTofu state lives on the bastion host (`co-axm1-bastion`), so local checks run `tofu validate` only; `tofu plan` and `tofu apply` run on the bastion.
- **Unchanged (zero blast radius)**: All existing Incus bridges, ACLs, running containers, `vpn-gateway` (`51820–51823/udp`), `wg-ovn` (`51830/udp`), Ansible playbooks, `site.yml`, and `.woodpecker/` pipelines.
- **Unblocks follow-up change**: `migrate-workloads` (creating production `type = "ovn"` networks, ACLs, and migrating containers one by one).
