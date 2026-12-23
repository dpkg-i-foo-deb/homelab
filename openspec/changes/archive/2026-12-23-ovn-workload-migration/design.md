# Design

## Context

See [proposal.md](proposal.md) for motivation. Observed repository state and verified facts:

- **Underlay & Fabric**: `wg-ovn` (`10.250.0.0/24`, MTU `1420`, UDP `51830`), OVN-IC AZs `co-axm1` and `de-fsn1`, `ovn-uplink` (`10.240.0.1/24` CO, `10.241.0.1/24` DE), and `ovn-smoke` (`10.242.1.0/24` CO, `10.242.2.0/24` DE) are live and passed unfragmented `ping -c 4 -M do -s 1332` (`0%` loss, `~203 ms` avg RTT).
- **Lessons learned from `add-parallel-ovn-networks` & `roles/ovn_ic`**:
  1. Never declare `incus_server.ovn` (Incus omits default `unix:/run/ovn/ovnnb_db.sock`, causing a provider inconsistent-result error).
  2. Never override `external_ids:system-id` away from Debian's `/etc/openvswitch/system-id.conf`; doing so causes an `Encap(geneve, <wg-ip>)` unique-index constraint violation loop (`OVNSB commit failed`) and pins stale `requested-chassis` names on newly created instance ports.
  3. **OVN `ipv4.nat = true` is required behind a bridged `ovn-uplink`**: Incus's `pstrt.ovn-uplink` nftables chain masquerades only `10.240.0.0/24` / `10.241.0.0/24` (NOT `ipv4.routes`). With `ipv4.nat = false`, outbound internet packets left un-NATed and timed out on both sites. With `ipv4.nat = true`, `ovn-sbctl lflow-list` confirms SNAT matches strictly `outport == "incus-net*-lr-lrp-ext"`, restoring internet egress (`HTTP/2 200`) while preserving native source IPs across OVN-IC transit switches (`tcpdump` confirmed `10.242.1.2 > 10.242.2.2`). Keep `ipv4.routes` on `ovn-uplink`; note that Incus installs them as `proto static scope link` (without `via <router-ip>`), so legacy bridges and the host LAN remain isolated from direct inbound access to OVN container IPs.
  4. `security.port_isolation` is a `nic_bridged`-only option; `security.mac_filtering`, `security.ipv4_filtering`, and `security.ipv6_filtering` work natively on `nic_ovn`.
  5. `cube-server` OpenTofu state has unrelated pre-existing drift (`torrent` / `incus_project.default`), so applies on `cube-server` should remain targeted (`-target=`) until that drift is cleaned separately.
  6. **NEVER run `tofu destroy -target=module.networks.incus_network.management`** — OpenTofu cascades destroy to every `incus_instance` referencing `var.management_net.name` (`monitoring`, `remote`, `automation`, `bastion`). Always use **`tofu state rm module.networks.incus_network.management` + `incus network delete management` (only after NICs are detached) + `tofu apply`** (confirming `0 to destroy` in `tofu plan`!).
- **Current `management` consumers discovered**:
  - `co-axm1-hv-01`: `cube-server/providers.tofu:21` currently targets `https://10.0.1.1:8443` (MUST move to `https://192.168.8.10:8443` before destroying the Linux bridge!).
  - `de-fsn1-mon` (`monitoring.tofu`): `10.0.251.11`, has `security.port_isolation = true`.
  - `de-fsn1-remote` (`remote.tofu`): `10.0.251.10`, has `security.port_isolation = false`.
  - `co-axm1-ci` (`automation.tofu`): `10.0.1.11`, runs Woodpecker CI.
  - `co-axm1-bastion` (`bastion.tofu`): `10.0.1.10`, holds OpenTofu state, runs Ansible to all 20 hosts, hosts `wg_admin` (`10.0.203.11`).
  - `co-axm1-vpn-gw` (`eth3`, `10.0.1.20`) and `de-fsn1-vpn-gw` (`eth3`, `10.0.251.20`). Both also attach to `transit` (`10.0.6.20` CO, `10.0.252.20` DE).
  - `de-fsn1-sec` is on `trusted` (`10.0.254.10`), not `management`.
- **Test containers kept**: `ovn-test-co` and `ovn-test-de` remain on `ovn-smoke` for debugging until cleanup later.
- **Outcome (`2026-12-23`)**: Cutover of both `de-fsn1` and `co-axm1` `management` is live, OpenTofu-reconciled, and reboot-verified on both hypervisors. Replacing `cube`'s `enp4s0` with `br0` (`type = "physical"` uplink) was **explicitly rejected**, and the user **accepted pure-VPC network isolation (Option B)** for improved security. Historical unrotated `ovn-controller.log` files (`625M` on `de-fsn1-hv-01`, `1.4G` on `co-axm1-hv-01`) were truncated after confirming clean post-reboot logs.

## Goals / Non-Goals

**Goals:**
- Recycle `10.0.1.0/24` and `10.0.251.0/24` directly onto `type = "ovn"` networks named `management` with zero IP churn in `hosts.yaml`, `management-ingress-acl`, or Caddy templates.
- Keep `co-axm1-hv-01` Incus API access (`https://192.168.8.10:8443`) and direct SSH (`192.168.8.10` / `46.224.174.85`) independent of `management`.
- Remove `eth3` (`management`) from both `vpn-gateway` containers and preserve pure-VPC isolation between OVN `management` and legacy bridges/LAN (Option B).
- Confirm `wg-ovn`, `ovn-ic`, `ovn-controller`, `ovn-ic-db`, and all `management` containers recover automatically after rebooting each hypervisor one at a time.

**Non-Goals:**
- Maintaining duplicate `ovn-mgmt` + legacy `management` networks or `10.243.x.0/24` subnets.
- Implementing OVN Network ACL micro-segmentation replacing `security.port_isolation` (deferred to a follow-up change).
- Migrating `trusted`, `dmz`, `monitoring`, `dns`, `reverse-proxy`, `transit`, `torrent`, or `untrusted`.
- Fixing unrelated `torrent` / `incus_project.default` drift on `cube-server`.
- Removing `ovn-test-co` / `ovn-test-de`.

## Decisions

### 1. Recycled Network Configuration (Zero IP Churn)

| Site | Resource | Key Settings |
| :--- | :--- | :--- |
| `co-axm1` | `cube-server/providers.tofu` | `address = "https://192.168.8.10:8443"` (changed **first**) |
| `co-axm1` | `ovn-uplink` | `ipv4.routes = "10.242.1.0/24,10.0.1.0/24"` (updated during cutover after bridge removal) |
| `de-fsn1` | `ovn-uplink` | `ipv4.routes = "10.242.2.0/24,10.0.251.0/24"` (updated during cutover after bridge removal) |
| `co-axm1` | `management` (`type = "ovn"`) | `network = "ovn-uplink"`, `ipv4.address = "10.0.1.1/24"`, `ipv4.nat = true`, `bridge.mtu = "1360"`, `dns.nameservers = "10.0.2.5"`, `ipv6.address = "none"` |
| `de-fsn1` | `management` (`type = "ovn"`) | `network = "ovn-uplink"`, `ipv4.address = "10.0.251.1/24"`, `ipv4.nat = true`, `bridge.mtu = "1360"`, `ipv6.address = "none"` |
| Both | `incus_network_peer.management_remote` | `name = "ovn-ic-peer"`, `network = "management"`, `type = "remote"`, `target_integration = "ovn-ic"` → `ts-incus-ovn-ic-default-management` |

*Alternative considered*: Standing up a parallel `ovn-mgmt` (`10.243.x.0/24`). Rejected by the user to avoid duplicate networks and IP churn across inventory/ACLs/proxies, given direct hypervisor shell access.

### 2. Cutover Sequence Per Site (Handling Overlapping CIDR & `type` Immutability)
Incus cannot change `incus_network.management` from `type = "bridge"` to `type = "ovn"` in place, and the kernel cannot hold `10.0.1.0/24` (or `10.0.251.0/24`) on both a Linux bridge and `ovn-uplink` `ipv4.routes` at the same time. Per site, during a short planned window (~5–10 min):
1. Ensure hypervisor SSH and Incus CLI work out-of-band (`192.168.8.10` / `46.224.174.85`; on `cube-server`, `providers.tofu` already switched to `https://192.168.8.10:8443`).
2. Add persistent hypervisor host routes for unmigrated remote legacy subnets via `vpn-gateway`'s `transit` IP:
   - `co-axm1-hv-01`: `10.0.252.0/24, 10.0.253.0/24, 10.0.254.0/24 via 10.0.6.20` (and `10.0.200.0/22 via 10.0.6.20` if `wg_*` client subnets are needed).
   - `de-fsn1-hv-01`: `10.0.0.0/24, 10.0.2.0/24..10.0.8.0/24 via 10.0.252.20` (excluding `10.0.1.0/24`, which now traverses OVN-IC!).
   - Verify from each hypervisor that `vpn-gateway` forwards cleanly via `transit` (no `eth3` required).
3. Detach `eth0` from the site's `management` containers (stop them cleanly first or detach live) and detach/remove `eth3` from `vpn-gateway`.
4. Destroy the legacy `management` Linux bridge (releasing `10.0.1.0/24` or `10.0.251.0/24` from the host kernel).
5. Immediately update `ovn-uplink` `ipv4.routes` to add `10.0.1.0/24` (or `10.0.251.0/24`), create `incus_network.management` (`type = "ovn"`), and create `incus_network_peer.management_remote`.
6. Reattach the site's containers with their exact original static IPs (`security.port_isolation` removed on `monitoring` and `remote`; `mac`/`ipv4`/`ipv6_filtering` kept), and start/reboot them.

Do **`de-fsn1` first** (`monitoring`, `remote` — lower blast radius, doesn't hold OpenTofu state!), verify it recovers cleanly, and **then `co-axm1`** (`automation`, `bastion`). Note: `co-axm1-bastion` runs OpenTofu state, so the user can run `tofu apply` from `bastion` **before** detaching `bastion`, OR finish the brief `destroy bridge → create OVN → reattach bastion` via direct `incus` CLI commands on `co-axm1-hv-01` and reconcile OpenTofu state immediately afterward (`tofu plan` confirms zero drift)! Document that cleanly so there's zero chicken-and-egg surprise when `bastion` itself is detached!

### 3. Outbound NAT Verified on `ovn-smoke` and `management`
Both `ovn-smoke` and `management` use `ipv4.nat = true` behind bridged `ovn-uplink` on both sites (`co-axm1` and `de-fsn1`). `ovn-sbctl lflow-list` and `tcpdump` confirm SNAT matches strictly `outport == "incus-net*-lr-lrp-ext"`, restoring outbound internet egress (`HTTP/2 200`) while preserving native source IPs across OVN-IC transit switches (`10.242.1.2 > 10.242.2.2`, and `10.0.1.x ↔ 10.0.251.x`). Outbound traffic from OVN `management` to *local-site* unmigrated legacy bridges exits `ovn-uplink` SNATed as `10.240.0.x` / `10.241.0.x` (confirmed by all 12 `co-axm1` hosts succeeding in `ansible all -m ping`).

### 4. `security.port_isolation` Deferred to Follow-Up ACL Change
- Remove `security.port_isolation` from `monitoring.tofu` (`true`) and `remote.tofu` (`false`) so `nic_ovn` has no bridge-only flag.
- Keep `security.mac_filtering`, `security.ipv4_filtering`, and `security.ipv6_filtering` enabled.
- Implement distributed container-to-container isolation via OVN `incus_network_acl` in a dedicated follow-up OpenSpec change.

### 5. Pure-VPC Network Isolation (Option B Accepted)
- Replacing `cube-server`'s `enp4s0` with an unmanaged `br0` (`type = "physical"` uplink) is **explicitly rejected** to keep out-of-band hypervisor LAN connectivity safe.
- Under the accepted pure-VPC isolation model on managed `type = "bridge"` `ovn-uplink` (`scope link` `ipv4.routes`), direct inbound access from the `192.168.8.0/24` LAN (`10.0.1.10`) and unmigrated legacy bridges (`reverse-proxy` → Termix/Woodpecker) stays intentionally isolated for security until consuming networks migrate onto OVN (with local `incus_network_peer`) or explicit `incus_network_forward` entries are added.
- Neither hypervisor has `transit` static routes (`10.0.6.20` / `10.0.252.20`) configured. In `ansible all -m ping`, all 15 reachable hosts (all 12 `co-axm1` hosts + `de-fsn1-hv-01`, `de-fsn1-remote`, `de-fsn1-mon`) pass; the 5 unmigrated `de-fsn1` legacy-bridge containers (`10.0.252.20`, `10.0.253.10`, `10.0.254.10–12`) remain isolated until `dmz`/`trusted`/`transit` migrate onto OVN (accessible out-of-band via `de-fsn1-hv-01`).

## Risks / Trade-offs

- **[Risk] Chicken-and-egg when `co-axm1-bastion` runs `tofu apply` that detaches its own `eth0`** → Mitigation: Do `de-fsn1` first (while `bastion` stays online), and on `co-axm1` execute the brief detach/recreate/reattach step cleanly from `co-axm1-hv-01` (`192.168.8.10`) using `incus` CLI (or run `tofu` from a workstation with state copy), then immediately verify `tofu plan` shows zero drift from `bastion`.
- **[Risk] `cube-server` Incus API stops listening on `192.168.8.10:8443`** → Mitigation: Verify `incus config get core.https_address` and test `https://192.168.8.10:8443` **before** touching the `management` bridge.
- **[Risk] `vpn-gateway` `wg_mgmt` / `wg_admin` or firewall rules depend on `eth3`** → Mitigation: Inspect `ip route`, `wg show`, and `nft`/`iptables` on both `vpn-gateway` containers before removing `eth3`; keep rollback snapshot of `eth3` device config.
- **[Risk] Non-persistent host routes disappear on hypervisor reboot** → Mitigation: Persist the `transit` routes in each hypervisor's native network config and explicitly test cross-site legacy reachability (`10.0.1.10 → 10.0.253.10`) after rebooting both hypervisors.
- **[Risk] Outbound internet fails from non-NATed `ovn-uplink` `ipv4.routes`** → Mitigation: Test inside `ovn-test-co` / `ovn-test-de` on `ovn-smoke` **before** touching `management`.
- **[Risk] Unrelated dirty drift in `cube-server` (`torrent`, `incus_project.default`)** → Mitigation: Use targeted `-target=` applies on `cube-server`.

## Migration Plan

1. **Pre-cutover checks**: Run `ovn_ic.yml --tags verify` & `wireguard_underlay.yml --tags verify`; confirm `ovn-smoke` outbound HTTPS/APT works via `ovn-uplink`; confirm `incus config get core.https_address` on `co-axm1-hv-01` answers on `192.168.8.10:8443`; inspect `vpn-gateway` `eth3`/routes/firewall and persist hypervisor `transit` routes on both sites.
2. **Switch `cube-server/providers.tofu`** to `https://192.168.8.10:8443` and confirm `tofu plan` connects over `192.168.8.10:8443`.
3. **Cut over `de-fsn1` (`management` `10.0.251.0/24`)**: Detach `monitoring`, `remote`, and `vpn-gateway` `eth3`; replace `management` bridge with OVN `management` + expand `ovn-uplink` `ipv4.routes` + add `management_remote` peer; reattach `monitoring` (`10.0.251.11`) and `remote` (`10.0.251.10`) without `security.port_isolation`; reboot both containers and verify `ansible site_de_fsn1 -m ping`, Termix, monitoring, DNS, internet, and cross-site reachability.
4. **Cut over `co-axm1` (`management` `10.0.1.0/24`)**: Keep direct SSH open on `192.168.8.10`; detach `automation`, `bastion`, and `vpn-gateway` `eth3`; replace `management` bridge with OVN `management` + expand `ovn-uplink` `ipv4.routes` + add `management_remote` peer; reattach `automation` (`10.0.1.11`) and `bastion` (`10.0.1.10`); reboot both containers and verify `tofu plan` shows zero drift, `ansible all -m ping` reaches all 20 hosts, Woodpecker, `wg_admin`, DNS (`10.0.2.5`), and cross-site `ping -M do -s 1332 10.0.251.10` passes (`0%` loss).
5. **Staged hypervisor reboot tests**: Reboot `de-fsn1-hv-01` and verify full automatic recovery (`--tags verify`, container autostart, MTU `1360`, cross-site ping, legacy bridge routes). Repeat on `co-axm1-hv-01`.
6. **Rollback**: Recreate the Linux bridge `management` (`10.0.1.1/24` or `10.0.251.1/24`) directly via `incus` CLI on the hypervisor (removing the CIDR from `ovn-uplink` `ipv4.routes` first), reattach `eth0` (+ `vpn-gateway` `eth3`), and restart the containers.
