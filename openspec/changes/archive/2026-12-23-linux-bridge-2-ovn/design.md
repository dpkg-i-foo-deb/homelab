# Design

## Context

See [proposal.md](proposal.md). Observed repository state verified across `infra/` and `ansible/`:

- **Already on OVN (verified & reboot-tested in `ovn-workload-migration`)**:
  - `ovn-uplink` (stays `type = "bridge"`): `co-axm1` `10.240.0.1/24` (`ipv4.routes = "10.242.1.0/24,10.0.1.0/24"`), `de-fsn1` `10.241.0.1/24` (`ipv4.routes = "10.242.2.0/24,10.0.251.0/24"`).
  - `ovn-smoke` (`10.242.1.0/24` CO / `10.242.2.0/24` DE, remotely peered via `ovn-ic`; `ovn-test-co`/`ovn-test-de` kept for debugging).
  - `management` (`10.0.1.0/24` CO / `10.0.251.0/24` DE, remotely peered via `ovn-ic`).
- **Remaining 10 legacy bridges (`type = "bridge"`)**:
  - `co-axm1` (7): `untrusted` (`10.0.8.1/24`, empty), `torrent` (`10.0.4.1/24`), `reverse_proxy` (`10.0.5.1/24`), `monitoring` (`10.0.7.1/24`), `dns` (`10.0.2.1/24`), `trusted` (`10.0.0.1/24`), `transit` (`10.0.6.1/24`).
  - `de-fsn1` (3): `dmz` (`10.0.253.1/24`), `trusted` (`10.0.254.1/24`), `transit` (`10.0.252.1/24`).
- **Exact NIC flags to remove (observed via `rg`)**:
  - `security.port_isolation = true` (**14 NICs / 12 files**):
    - `co-axm1` (9): `dns.tofu` (`dns-home`, `dns-vpn`, `dns-homelab`), `torrent.tofu`, `registry.tofu`, `streaming.tofu`, `reverse-proxy.tofu`, `monitoring.tofu`, `code.tofu`.
    - `de-fsn1` (5): `dns.tofu`, `vpn.tofu`, `knowledge.tofu`, `security.tofu`, `reverse-proxy.tofu`.
  - Per-NIC `"ipv6.address" = "none"` (**9 NICs / 7 files**, all on `co-axm1`): `dns.tofu` (×3), `torrent.tofu`, `registry.tofu`, `streaming.tofu`, `reverse-proxy.tofu`, `monitoring.tofu`, `code.tofu`.
- **Legacy `ipv4.dhcp.routes` found (observed via `rg`)**:
  - `cube-server/networks/monitoring.tofu`: `"0.0.0.0/0,10.0.7.1,10.0.253.0/24,10.0.7.20"`
  - `cube-server/networks/reverse-proxy.tofu`: `"0.0.0.0/0,10.0.5.1"`
  - `vps-hetzner/networks/dmz.tofu`: `"0.0.0.0/0,10.0.253.1,10.0.5.0/24,10.0.253.20,10.0.7.0/24,10.0.253.20"`
  - `vps-hetzner/networks/transit.tofu`: `"0.0.0.0/0,10.0.252.1"`
- **Public host port bindings on `de-fsn1-hv-01` (observed via `rg`, zero truncation)**:
  - `reverse-proxy.tofu`: `tcp/udp:46.224.174.85:80 → 0.0.0.0:80` (`nat = "true"`), `tcp/udp:46.224.174.85:443 → 0.0.0.0:443` (`nat = "true"`).
  - `vpn-gateway.tofu`: `udp:0.0.0.0:51820–51823 → udp:10.0.252.20:51820–51823` (`nat = "true"`).
  - No `type = "proxy"` devices exist in `cube-server/`.
- **Cross-network traffic graph (observed from Caddy templates, `group_vars/all.yml`, `hosts.yaml`, `dns.nameservers`)**:
  - `co-axm1` `reverse_proxy` (`10.0.5.10`) → `management` (`10.0.1.11:8000` Woodpecker), `monitoring` (`10.0.7.10:3000` Grafana), `trusted` (`10.0.0.15:4181/8443` Code-Server, `10.0.0.13:4533/2283` Navidrome/Immich, `10.0.0.14:5000` Zot).
  - `de-fsn1` `dmz` (`10.0.253.10`) → `management` (`10.0.251.10:8080` Termix), `trusted` (`10.0.254.10:8080/8081` Vaultwarden/Keycloak, `10.0.254.12:8080` Headscale, `10.0.254.11:4180/8080` Trilium), `co-axm1` `reverse_proxy` (`https://lan.<svc>...`), `co-axm1` `monitoring` (`http://10.0.7.10:3100` in `promtail-caddy.yaml.j2`).
  - `co-axm1` `dns` (`10.0.2.5`) → referenced by `dns.nameservers` on every `co-axm1` network except `dns` itself.
  - `management` (`bastion` `10.0.1.10` / `de-fsn1-remote` `10.0.251.10`) → needs reachability to all 20 Ansible hosts.
- **Proven gotchas from `ovn-workload-migration` (see `AGENTS.md`)**:
  1. Never run `tofu destroy -target=module.networks.incus_network.<name>` (cascades to every referencing `incus_instance`). Always: detach NICs → `incus network delete <name>` → `tofu state rm module.networks.incus_network.<name>` → verify `0 to destroy` → `tofu apply`.
  2. Always set `ipv4.nat = true` on `type = "ovn"` networks behind bridged `ovn-uplink`.
  3. Always set `bridge.mtu = "1360"` and `ipv6.address = "none"` on each OVN network; omit per-NIC `ipv6.address = "none"` and `security.port_isolation`.
  4. `incus_network_peer` does not implement `tofu import` in `lxc/incus` `1.2.1`.
  5. Keep Debian's `/etc/openvswitch/system-id.conf` authoritative; do not declare `incus_server.ovn`.
  6. Keep `cube-server` applies targeted (`-target=`) until pre-existing `torrent` / `incus_project.default` drift is reconciled.
  7. Never modify `cube-server`'s `enp4s0` into `br0` (Option B pure-VPC isolation is accepted).

## Goals / Non-Goals

**Goals:**
- Migrate all 10 remaining legacy bridges onto `type = "ovn"` with zero IP churn, removing all 14 `security.port_isolation` flags and 9 per-NIC `ipv6.address = "none"` flags.
- Migrate strictly in dependency order, keeping `transit` (`co-axm1` `10.0.6.0/24` and `de-fsn1` `10.0.252.0/24`) **last**.
- Replace implicit bridge/DHCP routing with explicit `incus_network_peer` (`type = "local"` and `type = "remote"` via `ovn-ic`).
- Reach `20/20` `SUCCESS` on `ansible all -m ping --ask-vault-pass` and verify all Caddy/public services and `51820–51823/udp` WireGuard listeners.

**Non-Goals:**
- Designing or deploying distributed Incus OVN Network ACLs (deferred to a separate follow-up change; `security.port_isolation` is removed here only).
- Changing `co-axm1-hv-01`'s `enp4s0` or abandoning Option B pure-VPC isolation.
- Renumbering any subnet or container IP.
- Migrating external WireGuard client subnets (`10.0.200.0/22`).

## Decisions

### 1. Migration Order (`transit` Strictly Last)

| Phase | Site(s) | Network(s) | Containers | Key Peers Added |
| :--- | :--- | :--- | :--- | :--- |
| 0 | Both | *(Pre-flight)* | — | Verify fabric, `proxy` device `nic_ovn` compatibility, and mismatched-name cross-site path |
| 1 | `co-axm1` | `untrusted` (`10.0.8.0/24`) | *(none)* | *(none; optional `dns` later)* |
| 2a | `de-fsn1` | `dmz` (`10.0.253.0/24`) | `reverse-proxy`, `vpn-gateway` `eth2` | local: `dmz ↔ management` (restores Termix) |
| 2b | `co-axm1` | `reverse_proxy` (`10.0.5.0/24`) | `reverse-proxy`, `vpn-gateway` `eth2` | local: `reverse_proxy ↔ management` (restores Woodpecker) |
| 3 | `co-axm1` | `monitoring` (`10.0.7.0/24`) | `monitoring`, `vpn-gateway` `eth4` | local: `monitoring ↔ reverse_proxy`, `monitoring ↔ management` |
| 4 | `co-axm1` | `dns` (`10.0.2.0/24`) | `dns-home`, `dns-vpn`, `dns-homelab` | local: `dns ↔ management`, `reverse_proxy`, `monitoring`, `untrusted` |
| 5a | `de-fsn1` | `trusted` (`10.0.254.0/24`) | `dns`, `security`, `knowledge`, `vpn`, `vpn-gateway` `eth1` | local: `trusted ↔ dmz`, `trusted ↔ management` |
| 5b | `co-axm1` | `trusted` (`10.0.0.0/24`) | `streaming`, `registry`, `code`, `vpn-gateway` `eth1` | remote: `trusted ↔ trusted` (`ovn-ic`); local: `trusted ↔ reverse_proxy`, `dns`, `monitoring`, `management` |
| 6 | `co-axm1` | `torrent` (`10.0.4.0/24`) | `torrent` | local: `torrent ↔ dns` (reconcile pre-existing drift first) |
| 7a | `de-fsn1` | `transit` (`10.0.252.0/24`) | `vpn-gateway` `eth0` | local: `transit ↔ management` |
| 7b | `co-axm1` | `transit` (`10.0.6.0/24`) | `vpn-gateway` `eth0` | remote: `transit ↔ transit` (`ovn-ic`); local: `transit ↔ management` |

### 2. Per-Network Cutover Template (Zero `tofu destroy`)
For each network `<net>` (executed from an out-of-band SSH session, never from a container attached to `<net>`):
1. Update the `.tofu` network file (`type = "ovn"`, `network = incus_network.ovn_uplink.name`, `ipv4.nat = true`, `ipv6.address = "none"`, `bridge.mtu = "1360"`, drop `ipv4.dhcp.routes`).
2. Update referencing container `.tofu` files: remove `security.port_isolation` and per-NIC `ipv6.address = "none"`. Keep `mac`/`ipv4`/`ipv6_filtering` on workload NICs; keep `mac_filtering` only on `vpn-gateway` NICs.
3. Expand `ovn-uplink.tofu` `ipv4.routes` to add `<net>`'s CIDR.
4. Add `incus_network_peer` resources in `ovn.tofu`.
5. Detach all container NICs on `<net>` (stop containers cleanly if needed) and delete the empty legacy bridge: `incus network delete <net>`.
6. Run `tofu state rm module.networks.incus_network.<tf_name>`.
7. Run targeted `tofu plan` and **confirm `0 to destroy`**, then `tofu apply`.
8. Start containers, verify IP + MTU `1360`, outbound HTTPS, local/remote peers, and relevant service endpoints before starting the next phase.

### 3. Mismatched-Name Cross-Site Flows (`de-fsn1` `dmz` ↔ `co-axm1` `reverse_proxy` / `monitoring`)
Incus OVN-IC remote peering matches `(integration, project, network_name)`. Because `de-fsn1` uses `dmz` (`10.0.253.0/24`) while `co-axm1` uses `reverse_proxy` (`10.0.5.0/24`) and `monitoring` (`10.0.7.0/24`), **Phase 0 MUST confirm** which strategy to apply before dropping legacy `ipv4.dhcp.routes` in Phase 2/3:
- **Option 1 (zero rename, recommended if supported):** Check whether `lxc/incus` `1.2.1` supports `incus_network_peer` `type = "remote"` targeting a differently-named remote network (or peering both via a shared-name bridge/OVN network such as `dmz` or `cross-site` with local peers on each side).
- **Option 2 (temporary `incus_network_forward` / `vpn-gateway` during transition):** Keep `de-fsn1` `dmz` reaching `co-axm1-proxy` (`https://lan.<svc>...`) and `co-axm1-mon` (`10.0.7.10:3100`) over the existing `vpn-gateway` tunnel or an `ovn-ic`-peered `transit` network once migrated.
- **Option 3 (network rename):** Rename `co-axm1` `reverse_proxy` → `dmz` (only if matching names everywhere is preferred; affects Terraform module outputs and `vpn-gateway` references).

### 4. `incus` `proxy` Devices (`nat = "true"`) on `nic_ovn`
`de-fsn1` currently binds:
- `reverse-proxy`: `tcp/udp:46.224.174.85:80/443 → 0.0.0.0:80/443` (`nat = "true"`)
- `vpn-gateway`: `udp:0.0.0.0:51820–51823 → udp:10.0.252.20:51820–51823` (`nat = "true"`)

Before detaching `dmz` (Phase 2a) or `transit` (Phase 7a), verify on `de-fsn1-hv-01` whether `lxc/incus` accepts `type = "proxy"` with `nat = "true"` on `nic_ovn` (using `connect = "tcp:10.0.253.10:80"` if needed, or replacing with `incus_network_forward` listening on `46.224.174.85` / an uplink IP). **Do not allocate any new host ports without re-checking all bindings first.** Note: `proxy` device `nat = false` (userspace relay) loses real client IP for HTTP/HTTPS; prefer `nat = true` with explicit container IP or `incus_network_forward`.

### 5. `security.port_isolation` Removal vs. Follow-Up ACL Change
Removing `security.port_isolation` removes same-bridge L2 container-to-container isolation on `dns`, `trusted`, and `reverse_proxy`/`dmz` temporarily until the follow-up **distributed Incus OVN Network ACLs** change is applied. Anti-spoofing (`security.mac_filtering`, `security.ipv4_filtering`, `security.ipv6_filtering`) remains enforced natively by OVN on every workload NIC. Keep the gap window short by proposing the ACL change right after (or alongside) Phase 5.

### 6. External & Legacy DNS Ingress Continuity (`co-axm1` `dns` Phase 4)
Moving `dns` (`10.0.2.0/24`) onto OVN isolates it under Option B pure-VPC isolation, which affects **two critical non-OVN DNS consumers**:
1. **Home LAN / GL.iNet router** (`Manual DNS: 10.0.2.2#53`, applied to LAN and router VPN tunnels) → cannot reach `10.0.2.2` directly after cutover.
2. **Unmigrated legacy bridges during Phases 4–7** (`trusted` `10.0.0.0/24`, `torrent` `10.0.4.0/24`, `transit` `10.0.6.0/24`) → all configure `dns.nameservers = "10.0.2.5"`. *(Note: `ansible/playbooks/torrent.yml` also has a stale reference to `10.0.2.3` to double-check in Phase 6.)*

**Solution (100% declarative OpenTofu — zero custom `nftables`!):**
- **`incus_network_forward` `dns_home` on `dns` (`10.240.0.240` → `10.0.2.2:53` TCP+UDP)** chained with **`incus_network_forward` `ovn_uplink_dns_home` on `ovn-uplink` (`192.168.8.10` → `10.240.0.240:53` TCP+UDP)**. Verified live on `co-axm1-hv-01`: `192.168.8.10:53` is free (`dnsmasq` only binds `10.240.0.1` and legacy `10.0.x.1`), and Incus natively accepts `incus network forward create ovn-uplink 192.168.8.10` (persisted in Incus DB + OpenTofu state, survives reboots automatically, preserves real client IPs on TCP+UDP).
  - Safety net: add a temporary fallback DNS (`1.1.1.1`) as DNS Server 2 on the GL.iNet router during the brief cutover, switch DNS Server 1 to `192.168.8.10#53`, verify `dig @192.168.8.10`, then remove `1.1.1.1`.
- **Temporary `incus_network_forward` `dns_homelab_legacy` on `dns` (`10.240.0.241` → `10.0.2.5:53` TCP+UDP)** so unmigrated legacy bridges (`trusted`, `torrent`, `transit`) can temporarily resolve via `dns.nameservers = "10.240.0.241"` (no custom `nftables` needed!) until Phases 5–7 migrate them onto OVN and peer locally with `dns`.
- **Mutual local OVN peers:** `dns ↔ management`, `dns ↔ reverse_proxy`, `dns ↔ monitoring`, `dns ↔ untrusted` (so migrated OVN networks query `10.0.2.5` natively without NAT).
- **Also verify `de-fsn1` `dmz` upgrade:** apply the same chained native `incus_network_forward` on `de-fsn1` `ovn-uplink` (`46.224.174.85` → `10.241.0.240` for `80`/`443` TCP+UDP) and delete the temporary in-memory `inet ovn_ingress` `nft` table.
- **Also verify before cutover:** whether any external/WireGuard client queries `dns-vpn` (`10.0.2.4:53`) directly from outside OVN (if so, add a matching chained forward `10.240.0.242` → `10.0.2.4:53`).

## Risks / Trade-offs

- **[Risk] `tofu destroy` cascade on shared networks (`trusted`, `dns`)** → Mitigation: Always `tofu state rm` + `incus network delete` + verify `0 to destroy` in `tofu plan`.
- **[Risk] Operator lockout during `co-axm1` `trusted` cutover (`code-server` at `10.0.0.15`)** → Mitigation: Execute Phase 5b from an external SSH session to `192.168.8.10` (`incus shell bastion`), never from inside `code-server`.
- **[Risk] DNS outage during Phase 4 (`10.0.2.5`)** → Mitigation: Keep `dns-home`/`dns-vpn`/`dns-homelab` downtime brief (~2–3 min), verify `dns` local peers to all already-migrated OVN networks immediately, and test `dig` from `bastion` and `reverse-proxy` before proceeding.
- **[Risk] Pre-existing `torrent` / `incus_project.default` drift on `cube-server`** → Mitigation: Reconcile or isolate `torrent` drift before Phase 6; keep `-target=` on `cube-server` applies.
- **[Risk] Public HTTP/HTTPS (`80`/`443`) or WireGuard (`51820–51823/udp`) drop on `de-fsn1` if `proxy` device `nat = true` rejects `nic_ovn`** → Mitigation: Test on `ovn-test-de` (non-conflicting high test port) in Phase 0 before touching `dmz` or `transit`.
- **[Risk] Breaking legacy cross-site traffic by migrating `transit` too early** → Mitigation: Keep `transit` strictly in Phase 7 after Phases 1–6 pass.
- **[Risk] Temporary loss of L2 `port_isolation` within multi-container networks (`dns`, `trusted`)** → Mitigation: Keep `mac`/`ipv4`/`ipv6_filtering` on; follow up immediately with distributed OVN Network ACLs.
- **[Risk] Unpeered `management` ↔ workload networks breaks `bastion` Ansible reachability** → Mitigation: Include `management` in local peering for every migrated network so `bastion` reaches all 20 hosts natively.

## Migration Plan

1. Execute **Phase 0** pre-flight checks (`--tags verify`, `proxy` device test on `ovn-test-de`, confirm mismatched-name cross-site peering strategy).
2. Execute **Phases 1 → 6** sequentially, verifying service health, MTU `1360`, and `tofu plan` zero-drift after each phase before starting the next.
3. Execute **Phase 7 (`transit`)** last — `de-fsn1` first, then `co-axm1` — verifying `51820–51823/udp` WireGuard handshakes and `20/20` `ansible all -m ping`.
4. **Rollback per phase:** Remove the CIDR from `ovn-uplink` `ipv4.routes`, delete the OVN network and its peers via `incus` CLI, recreate the legacy bridge with the exact original CIDR, reattach NICs (with `security.port_isolation` / `ipv6.address = "none"` if desired), and restart containers.
