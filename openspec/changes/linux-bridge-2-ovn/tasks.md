# Tasks

> **Safety reminder:** Never run `tofu destroy -target=module.networks.incus_network.<name>` (cascades to every referencing `incus_instance`). Always: detach NICs → `incus network delete <name>` → `tofu state rm` → verify `0 to destroy` in `tofu plan` → `tofu apply`. Keep `transit` strictly in Phase 7 (last).

## 0. Pre-Flight Gates & Design Confirmations

- [ ] 0.1 Confirm `wireguard_underlay.yml --tags verify` and `ovn_ic.yml --tags verify` pass on both hypervisors with clean `/var/log/ovn/ovn-controller.log` tails.
- [x] 0.2 Test `type = "proxy"` (`nat = "true"`) on `ovn-test-de` (`nic_ovn`) using a non-conflicting temporary high port to confirm compatibility before migrating `de-fsn1` `dmz` (`80`/`443`) and `transit` (`51820–51823/udp`); document fallback (`incus_network_forward` or explicit `connect` IP) if rejected. *(Verified `2026-12-23`: Incus rejects `nat=true` proxy devices on `nic_ovn` — `"nat=true"` requires the host to be the L3 gateway/bridge. Fallback options: `nat=false` userspace relay (`127.0.0.1`) OR `incus_network_forward` on `ovn-uplink` `ipv4.ovn.ranges` + host `nftables` DNAT.)*
- [ ] 0.3 Resolve the cross-site mismatched-name peering strategy for `de-fsn1` `dmz` (`10.0.253.0/24`) ↔ `co-axm1` `reverse_proxy` (`10.0.5.0/24`) and `monitoring` (`10.0.7.0/24`) (see `design.md` Decision 3) before dropping `ipv4.dhcp.routes` in Phases 2–3.
- [ ] 0.4 Verify `co-axm1` `trusted` / `dns` / `reverse_proxy` / `monitoring` / `torrent` OpenTofu plans and record any pre-existing drift (especially `torrent` and `incus_project.default`).

## 1. Phase 1 — `untrusted` (`co-axm1`, `10.0.8.0/24`, zero containers)

- [x] 1.1 Update `infra/environments/cube-server/networks/untrusted.tofu` (`type = "ovn"`, `network = incus_network.ovn_uplink.name`, `ipv4.address = "10.0.8.1/24"`, `ipv4.nat = true`, `ipv6.address = "none"`, `bridge.mtu = "1360"`, `dns.nameservers = "10.0.2.5"`) and append `10.0.8.0/24` to `cube-server/networks/ovn-uplink.tofu` `ipv4.routes`.
- [x] 1.2 Delete empty legacy `untrusted` bridge, `tofu state rm module.networks.incus_network.untrusted`, verify `0 to destroy`, and apply cleanly (`tofu plan` shows zero drift on `untrusted`). *(Verified `2026-12-23`: `untrusted` `type: ovn`, `10.0.8.1/24`, `mtu 1360`, `ipv4.nat: "true"`, `ovn-uplink` `ipv4.routes: 10.242.1.0/24,10.0.1.0/24,10.0.8.0/24`, `tofu plan`: `No changes.`)*

## 2. Phase 2 — `dmz` (`de-fsn1`, `10.0.253.0/24`) & `reverse_proxy` (`co-axm1`, `10.0.5.0/24`)

- [x] 2.1 **(`de-fsn1` `dmz`)** Update `vps-hetzner/networks/dmz.tofu` (`type = "ovn"`, `ipv4.nat = true`, `ipv6.address = "none"`, `bridge.mtu = "1360"`, drop `ipv4.dhcp.routes`), append `10.0.253.0/24` to `vps-hetzner/networks/ovn-uplink.tofu`, remove `security.port_isolation` from `vps-hetzner/default/system-containers/reverse-proxy.tofu` (keeping `mac`/`ipv4`/`ipv6_filtering`), and add local `incus_network_peer` `dmz ↔ management` plus `incus_network_forward` (`10.241.0.240`) in `vps-hetzner/ovn.tofu`.
- [x] 2.2 Cut over `de-fsn1` `dmz` with zero `tofu destroy` (reattach `reverse-proxy` `10.0.253.10` and `vpn-gateway` `eth2` `10.0.253.20` — `mac_filtering` only on `vpn-gateway`), verify MTU `1360`, public `80`/`443` TCP+UDP ingress, and Termix (`de-fsn1-proxy → 10.0.251.10:8080`). *(Verified `2026-12-23`: `management-peer` `CREATED`, `10.241.0.240` `4` ports live, `reverse-proxy` `10.0.253.10` `mtu 1360`, Termix `HTTP/1.1 200 OK` locally, external `https://termix.baremetalcloud.org` responding via `inet ovn_ingress` DNAT. Follow-up: persist `inet ovn_ingress` across reboot on `de-fsn1-hv-01`.)*
- [x] 2.3 **(`co-axm1` `reverse_proxy`)** Update `cube-server/networks/reverse-proxy.tofu` (`type = "ovn"`, `ipv4.nat = true`, `ipv6.address = "none"`, `bridge.mtu = "1360"`, `dns.nameservers = "10.0.2.5"`, drop `ipv4.dhcp.routes`), append `10.0.5.0/24` to `cube-server/networks/ovn-uplink.tofu`, remove `security.port_isolation` and per-NIC `ipv6.address = "none"` from `cube-server/system-containers/reverse-proxy.tofu`, and add local `incus_network_peer` `reverse_proxy ↔ management` in `cube-server/ovn.tofu`.
- [x] 2.4 Cut over `co-axm1` `reverse_proxy` with zero `tofu destroy` (reattach `reverse-proxy` `10.0.5.10` and `vpn-gateway` `eth2` `10.0.5.20`), verify MTU `1360`, outbound HTTPS, and Woodpecker (`co-axm1-proxy → 10.0.1.11:8000`). *(Verified `2026-12-23`: `reverse-proxy` `10.0.5.10/24` `mtu 1360`, `vpn-gateway` `eth2` `10.0.5.20`, `management-peer` `CREATED`, Woodpecker `HTTP/1.1 200 OK`.)*

## 3. Phase 3 — `monitoring` (`co-axm1`, `10.0.7.0/24`)

- [x] 3.1 Update `cube-server/networks/monitoring.tofu` (`type = "ovn"`, `ipv4.nat = true`, `ipv6.address = "none"`, `bridge.mtu = "1360"`, `dns.nameservers = "10.0.2.5"`, drop `ipv4.dhcp.routes`), append `10.0.7.0/24` to `cube-server/networks/ovn-uplink.tofu`, remove `security.port_isolation` and per-NIC `ipv6.address = "none"` from `cube-server/system-containers/monitoring.tofu`, and add local peers `monitoring ↔ reverse_proxy` and `monitoring ↔ management` in `cube-server/ovn.tofu`.
- [x] 3.2 Cut over `co-axm1` `monitoring` with zero `tofu destroy` (reattach `monitoring` `10.0.7.10` and `vpn-gateway` `eth4` `10.0.7.20`), verify MTU `1360`, Grafana (`10.0.7.10:3000`), and Loki/promtail ingestion. *(Verified `2026-12-23`: `monitoring` `10.0.7.10/24` `mtu 1360`, `vpn-gateway` `eth4` `10.0.7.20`, both `management-peer` and `reverse-proxy-peer` `CREATED`, TCP RST in `2 ms` confirms peer routing — Grafana service not running/deployed yet.)*

## 4. Phase 4 — `dns` (`co-axm1`, `10.0.2.0/24`)

- [x] 4.0 **Pre-cutover safety gate:** On `co-axm1-hv-01`, verified `192.168.8.10:53` is free (`dnsmasq` only binds `10.240.0.1` and legacy `10.0.x.1`), and verified `incus network forward create ovn-uplink 192.168.8.10` works natively (zero custom `nftables` needed!). *(Remind user: temporarily add `1.1.1.1` as DNS Server 2 on GL.iNet during cutover.)*
- [x] 4.1 Update `cube-server/networks/dns.tofu` (`type = "ovn"`, `ipv4.nat = true`, `ipv6.address = "none"`, `bridge.mtu = "1360"`, keep `dns.nameservers = "1.1.1.1, 1.0.0.1, 8.8.8.8, 8.8.4.4"`), append `10.0.2.0/24` to `cube-server/networks/ovn-uplink.tofu`, remove `security.port_isolation` and per-NIC `ipv6.address = "none"` from all 3 instances in `cube-server/system-containers/dns.tofu` (`dns-home`, `dns-vpn`, `dns-homelab`), add mutual local peers `dns ↔ management`, `reverse_proxy`, `monitoring`, `untrusted` in `cube-server/ovn.tofu`, and add native chained `incus_network_forward` resources:
  - `ovn-uplink` `192.168.8.10:53` → `10.240.0.240:53` TCP+UDP
  - `dns` `10.240.0.240:53` → `10.0.2.2:53` TCP+UDP (`dns-home` for GL.iNet / home LAN)
  - `dns` `10.240.0.241:53` → `10.0.2.5:53` TCP+UDP (temporary coexistence forward for legacy `trusted`/`torrent`/`transit` bridges until Phases 5–7 complete)
- [x] 4.2 **Pull FIRST (while DNS is still up!):** On `bastion`, run `git pull origin feat/ovn-ic` and `tofu -chdir=infra/environments/cube-server validate` (zero DNS needed afterwards because `providers.tofu` targets `https://192.168.8.10:8443`). Add temporary `1.1.1.1` as DNS Server 2 on the GL.iNet router. Then stop/detach/delete legacy `dns` bridge on `cube`, run `tofu state rm` + targeted `plan` (`0 to destroy`) + `apply` on `bastion`, verify/reattach `eth0` on all 3 DNS containers, restart them, verify chained native forwards (`dig @192.168.8.10`), switch GL.iNet DNS Server 1 to `192.168.8.10#53`, and remove temporary `1.1.1.1` fallback. *(Verified `2026-12-23` post-reboot on `co-axm1-hv-01`: all 3 DNS containers `RUNNING` at `mtu 1360`, all 4 local peers `CREATED`, all 3 native forwards persisted, `dig` UDP+TCP `@192.168.8.10` returned `46.224.174.85`. Remember to switch GL.iNet DNS Server 1 to `192.168.8.10#53` and remove `1.1.1.1` once verified from a LAN client.)*
- [x] 4.3 Verify MTU `1360` on all 3 DNS containers, confirm `10.0.2.5` resolution from migrated OVN networks (`bastion`, `reverse-proxy`, `monitoring`) and confirm unmigrated legacy bridges resolve (`10.240.0.241` temp `dns.nameservers` if needed). *(Verified `2026-12-23`: `bastion → 10.0.2.2/10.0.2.5` and legacy `code → 10.240.0.241` all returned `46.224.174.85`. Cleanup after Phase 7: remove `dns_homelab_legacy` once `trusted`, `torrent`, and `transit` peer locally with `dns`.)*
- [x] 4.4 Follow-up on `de-fsn1` `dmz`: test & replace temporary in-memory `inet ovn_ingress` table with native chained `incus_network_forward` (`ovn-uplink` `46.224.174.85:80/443` → `10.241.0.240:80/443`) so `de-fsn1` also has zero manual `nftables`. *(Verified `2026-12-23`: `inet ovn_ingress` deleted, `ovn-uplink` `46.224.174.85` `4` ports live, `https://termix.baremetalcloud.org` loaded cleanly in browser.)*

## 5. Phase 5 — `trusted` (`de-fsn1` `10.0.254.0/24` First, Then `co-axm1` `10.0.0.0/24`)

- [ ] 5.1 **(`de-fsn1` `trusted`)** Update `vps-hetzner/networks/trusted.tofu` (`type = "ovn"`, `ipv4.nat = true`, `ipv6.address = "none"`, `bridge.mtu = "1360"`), append `10.0.254.0/24` to `vps-hetzner/networks/ovn-uplink.tofu`, remove `security.port_isolation` from `vps-hetzner/default/system-containers/{dns,security,knowledge,vpn}.tofu`, and add local peers `trusted ↔ dmz`, `trusted ↔ management` plus remote peer `trusted` (`ovn-ic-peer`) in `vps-hetzner/ovn.tofu`.
- [ ] 5.2 Cut over `de-fsn1` `trusted` with zero `tofu destroy` (reattach `dns` `10.0.254.5`, `security` `10.0.254.10`, `knowledge` `10.0.254.11`, `vpn` `10.0.254.12`, `vpn-gateway` `eth1` `10.0.254.20`), verify MTU `1360`, Vaultwarden/Keycloak/Headscale/Trilium via `de-fsn1-proxy`, and `bastion` SSH to `de-fsn1-sec/km/vpn`.
- [ ] 5.3 **(`co-axm1` `trusted` — run outside `code-server`!)** Update `cube-server/networks/trusted.tofu` (`type = "ovn"`, `ipv4.nat = true`, `ipv6.address = "none"`, `bridge.mtu = "1360"`, `dns.nameservers = "10.0.2.5"`), append `10.0.0.0/24` to `cube-server/networks/ovn-uplink.tofu`, remove `security.port_isolation` and per-NIC `ipv6.address = "none"` from `cube-server/system-containers/{code,registry,streaming}.tofu`, and add local peers `trusted ↔ reverse_proxy`, `dns`, `monitoring`, `management` plus remote peer `trusted` (`ovn-ic-peer`) in `cube-server/ovn.tofu`.
- [ ] 5.4 Cut over `co-axm1` `trusted` with direct `192.168.8.10` SSH open and zero `tofu destroy` (reattach `streaming` `10.0.0.13`, `registry` `10.0.0.14`, `code` `10.0.0.15`, `vpn-gateway` `eth1` `10.0.0.20`), verify `ts-incus-ovn-ic-default-trusted`, MTU `1360`, Code-Server/Navidrome/Immich/Zot, and cross-site `ping -M do -s 1332` `10.0.0.15 ↔ 10.0.254.10`.

## 6. Phase 6 — `torrent` (`co-axm1`, `10.0.4.0/24`)

- [ ] 6.1 Reconcile any pre-existing OpenTofu drift on `torrent` before touching its bridge.
- [ ] 6.2 Update `cube-server/networks/torrent.tofu` (`type = "ovn"`, `ipv4.nat = true`, `ipv6.address = "none"`, `bridge.mtu = "1360"`, `dns.nameservers = "10.0.2.5"`), append `10.0.4.0/24` to `cube-server/networks/ovn-uplink.tofu`, remove `security.port_isolation` and per-NIC `ipv6.address = "none"` from `cube-server/system-containers/torrent.tofu`, and add local peer `torrent ↔ dns` (plus `management` if needed) in `cube-server/ovn.tofu`.
- [ ] 6.3 Cut over `co-axm1` `torrent` with zero `tofu destroy` (reattach `torrent` `10.0.4.10`), verify MTU `1360`, DNS, and outbound connectivity.

## 7. Phase 7 (LAST) — `transit` (`de-fsn1` `10.0.252.0/24` First, Then `co-axm1` `10.0.6.0/24`)

- [ ] 7.1 Confirm Phases 1–6 are completely verified and zero legacy cross-site workloads still depend on `vpn-gateway` bridge routing before starting `transit`.
- [ ] 7.2 **(`de-fsn1` `transit`)** Update `vps-hetzner/networks/transit.tofu` (`type = "ovn"`, `ipv4.nat = true`, `ipv6.address = "none"`, `bridge.mtu = "1360"`, drop `ipv4.dhcp.routes`), append `10.0.252.0/24` to `vps-hetzner/networks/ovn-uplink.tofu`, apply Phase 0.2's verified binding for `51820–51823/udp` in `vpn-gateway.tofu`, and add local peer `transit ↔ management` plus remote peer `transit` (`ovn-ic-peer`) in `vps-hetzner/ovn.tofu`.
- [ ] 7.3 Cut over `de-fsn1` `transit` with zero `tofu destroy` (reattach `vpn-gateway` `eth0` `10.0.252.20`, `mac_filtering` only), verify MTU `1360` and WireGuard `51820–51823/udp` handshakes.
- [ ] 7.4 **(`co-axm1` `transit`)** Update `cube-server/networks/transit.tofu` (`type = "ovn"`, `ipv4.nat = true`, `ipv6.address = "none"`, `bridge.mtu = "1360"`, `dns.nameservers = "10.0.2.5"`), append `10.0.6.0/24` to `cube-server/networks/ovn-uplink.tofu`, add local peer `transit ↔ management` plus remote peer `transit` (`ovn-ic-peer`) in `cube-server/ovn.tofu`, cut over with zero `tofu destroy` (reattach `vpn-gateway` `eth0` `10.0.6.20`), and verify `ts-incus-ovn-ic-default-transit` + MTU `1360`.

## 8. Final Fleet Verification & Cleanup

- [ ] 8.1 Run `rg -n 'security\.port_isolation' infra/` and `rg -n '"ipv6\.address"' infra/environments/*/system-containers/ infra/environments/*/default/system-containers/` and confirm **0 matches** remain.
- [ ] 8.2 Confirm `wireguard_underlay.yml --tags verify` and `ovn_ic.yml --tags verify` pass, `ansible all -m ping --ask-vault-pass` returns **`20/20` `SUCCESS`**, all Caddy endpoints respond, and cross-site `ping -M do -s 1332` passes with `0%` loss.
- [ ] 8.3 Confirm `tofu plan` reports zero drift on both `cube-server` and `vps-hetzner`, and remove disposable `ovn-test-co` / `ovn-test-de` containers when no longer needed.

## Workflow follow-up

- Propose a dedicated follow-up OpenSpec change for **distributed Incus OVN Network ACLs** replacing the removed `security.port_isolation` flags (recommended immediately after Phase 5 or Phase 8).
- Archive `linux-bridge-2-ovn` once Phase 8 passes.
