# Tasks

> **Safety reminder:** Plan only during `/openspec-propose`. Never destroy/recreate `incus_network_forward.ovn_uplink_dns_home` (`192.168.8.10`) or `incus_instance.reverse_proxy`. Keep `incus_network_integration.ovn_ic_peer` intact (`dns-mgmt`, `monitoring-mgmt`, `torrent-mgmt`, `untrusted-mgmt` still use it).

## 0. Pre-Flight & Backup (`co-axm1-hv-01` & `de-fsn1-hv-01`)

- [ ] 0.1 Confirm `co-axm1-proxy` (`reverse-proxy`) current `eth0` device config, active `reverse_proxy` forwards, and peers on `co-axm1` (`cube`) and `de-fsn1` (`hetzner-vps`).
- [ ] 0.2 Record current `incus network show reverse_proxy` and confirm no other container besides `reverse-proxy` is attached to `reverse_proxy`.
- [ ] 0.3 Ensure `co-axm1-bastion` has the latest branch checked out and clean OpenTofu state (`tofu plan` reports no unrelated pending changes in `cube-server` and `vps-hetzner`).

## 1. Update OpenTofu Configs (Repo Changes)

- [x] 1.1 Replace `infra/environments/cube-server/networks/reverse-proxy.tofu` with `infra/environments/cube-server/networks/dmz.tofu` (`resource "incus_network" "dmz"`, `name = "dmz"`, identical `10.0.5.1/24` / `bridge.mtu = "1360"` / `ipv4.nat = true` / `ipv6.address = "none"` / `dns.nameservers = "10.0.2.5"` config).
- [x] 1.2 Update `infra/environments/cube-server/networks/outputs.tofu` (`output "dmz"`), `infra/environments/cube-server/system-containers.tofu` (`dmz_net = module.networks.dmz`), `infra/environments/cube-server/system-containers/variables.tofu` (`variable "dmz_net"`), `infra/environments/cube-server/system-containers/reverse-proxy.tofu` (`network = var.dmz_net.name`), `infra/environments/cube-server/virtual-machines.tofu`, and `infra/environments/cube-server/virtual-machines/variables.tofu`.
- [x] 1.3 Update `infra/environments/cube-server/ovn.tofu`:
  - Replace the 8 local peering resources between `management`/`monitoring`/`dns`/`trusted` and `reverse_proxy` (`reverse-proxy-peer`) with `dmz` (`dmz-peer`).
  - Rename `incus_network_forward.reverse_proxy_lan` → `incus_network_forward.dmz_lan` targeting `module.networks.dmz.name` (same `10.240.0.242` and 4 ports), and update `incus_network_forward.ovn_uplink_dns_home`'s `depends_on` to reference `incus_network_forward.dmz_lan`.
  - Replace `incus_network_peer.reverse_proxy_edge_remote` (`edge-proxy` on `ovn_ic_peer`) with `incus_network_peer.dmz_remote` (`name = "ovn-ic-peer"`, `network = module.networks.dmz.name`, `target_integration = incus_network_integration.ovn_ic.name`).
  - Keep `incus_network_integration.ovn_ic_peer` and its `*-mgmt` peers untouched.
- [x] 1.4 Update `infra/environments/vps-hetzner/ovn.tofu`: replace `incus_network_peer.dmz_edge_remote` (`edge-proxy` on `ovn_ic_peer`) with `incus_network_peer.dmz_remote` (`name = "ovn-ic-peer"`, `network = module.networks.dmz.name`, `target_integration = incus_network_integration.ovn_ic.name`). Keep `ovn_ic_peer` and its `*-mgmt` peers untouched.
- [ ] 1.5 Validate OpenTofu syntax on both environments (`tofu -chdir=infra/environments/cube-server validate` and `tofu -chdir=infra/environments/vps-hetzner validate`).

## 2. Planned Cutover & OpenTofu Reconciliation (`co-axm1-hv-01`, `de-fsn1-hv-01`, `co-axm1-bastion`)

- [ ] 2.1 Brief maintenance window on `reverse-proxy` only:
  - Stop `reverse-proxy` and detach `eth0` from `reverse_proxy`.
  - Delete inner forward `10.240.0.242` on `reverse_proxy` (leaving `ovn-uplink 192.168.8.10` intact so DNS `53` stays up).
  - Delete the 8 local peers + `edge-proxy` remote peer on both `co-axm1` and `de-fsn1`.
  - Delete network `reverse_proxy` on `co-axm1`.
- [ ] 2.2 Recreate via `tofu apply` (or live Incus commands + `tofu state` import/rm):
  - Create `dmz` (`10.0.5.1/24`), the 4 local peering pairs (`dmz-peer`), the inner forward `10.240.0.242` (`dmz_lan`), and both standard `ovn-ic` `dmz` remote peers (`co-axm1` & `de-fsn1`).
  - Reattach `reverse-proxy`'s `eth0` to `dmz` (`ipv4.address=10.0.5.10`, `security.ipv4_filtering=true`, `security.ipv6_filtering=true`, `security.mac_filtering=true`) and start `reverse-proxy`.
- [ ] 2.3 Confirm `tofu plan` reports `No changes` on both `infra/environments/cube-server` and `infra/environments/vps-hetzner` (zero replacement planned for `incus_instance.reverse_proxy` or `ovn_uplink_dns_home`).

## 3. End-to-End Verification

- [ ] 3.1 Confirm `incus network peer list dmz` shows connected peers on both `co-axm1` and `de-fsn1`, and `ovn-nbctl lr-route-list` shows `10.0.253.0/24` on `co-axm1` `dmz` and `10.0.5.0/24` on `de-fsn1` `dmz`.
- [ ] 3.2 Verify home LAN ingress & DNS: `dig +short @192.168.8.10 baremetalcloud.org`, `dig +short @192.168.8.10 personal.code.baremetalcloud.org` (`192.168.8.10`), and `curl -sSI --resolve personal.code.baremetalcloud.org:443:192.168.8.10 https://personal.code.baremetalcloud.org`.
- [ ] 3.3 Verify internal & cross-site service paths from `co-axm1-proxy` (`10.0.5.10`): reach `co-axm1-ci` (`10.0.1.11`), `co-axm1-mon` (`10.0.7.10`), `co-axm1-dns-lab` (`10.0.2.5`), `co-axm1-media` (`10.0.0.13`), `co-axm1-reg` (`10.0.0.14`), `co-axm1-code` (`10.0.0.15`), and `de-fsn1-proxy` (`10.0.253.10`).
- [ ] 3.4 Verify `ansible all -m ping --ask-vault-pass` (`18/18` green) and Termix (`de-fsn1-remote`) reachability to `co-axm1-proxy`.

## 4. Living Documentation & Archive

- [x] 4.1 Update `README.md` Mermaid diagrams (1, 2, 3) and reference tables (Networks, Containers, Forwards) replacing `co-axm1` `reverse_proxy` / `edge-proxy` with `dmz` / `ovn-ic: dmz`.
- [ ] 4.2 Sync `co-axm1-dmz-network` and updated `co-axm1-lan-ingress` into `openspec/specs/`, archive `rename-co-axm1-reverse-proxy-to-dmz`, and update `openspec/ROADMAP.md` (note `ovn-ic-peer` remains active for `*-mgmt` peers).
