# Session Handoff — `ovn-workload-migration`

**Updated:** `2026-12-23`  
**Branch:** `feat/ovn-ic`  
**Status:** Complete (14/14 tasks verified; delta specs synced to `openspec/specs/`; ready to archive).

---

## 1. Verified Live Infrastructure State

- **`wg-ovn` underlay (`10.250.0.0/24`, UDP `51830`, MTU `1420`)**: Live and post-reboot verified on both hypervisors (`wireguard_underlay.yml --tags verify` `ok=15, changed=0, failed=0`).
- **OVN-IC fabric (`roles/ovn_ic`)**: Live and post-reboot verified (`ovn_ic.yml --tags verify` `ok=17, failed=0` on `co-axm1-hv-01`, `ok=24, failed=0` on `de-fsn1-hv-01`). Debian's `/etc/openvswitch/system-id.conf` is authoritative (`a3ae06fc-e93b-442b-b919-595cb32bab01` on `co-axm1-hv-01`, `b4935e7d-b608-4717-b507-9a98c1b4d9f9` on `de-fsn1-hv-01`).
- **`ovn-uplink` (managed `type = "bridge"`)**:
  - `co-axm1`: `10.240.0.1/24`, `ipv4.nat = true`, `ipv4.dhcp = false`, `ipv4.ovn.ranges = "10.240.0.10-10.240.0.250"`, `ipv4.routes = "10.242.1.0/24,10.0.1.0/24"`, `ipv6.address = "none"`.
  - `de-fsn1`: `10.241.0.1/24`, `ipv4.nat = true`, `ipv4.dhcp = false`, `ipv4.ovn.ranges = "10.241.0.10-10.241.0.250"`, `ipv4.routes = "10.242.2.0/24,10.0.251.0/24"`, `ipv6.address = "none"`.
- **`ovn-smoke` (`type = "ovn"`, `ipv4.nat = true`, `bridge.mtu = "1360"`, `ipv6.address = "none"`)**:
  - `co-axm1`: `10.242.1.1/24` (`ovn-test-co` kept for debugging).
  - `de-fsn1`: `10.242.2.1/24` (`ovn-test-de` kept for debugging).
- **`management` (`type = "ovn"`, `ipv4.nat = true`, `bridge.mtu = "1360"`, `ipv6.address = "none"`, remote peer `ovn-ic-peer` → `ts-incus-ovn-ic-default-management`)**:
  - **`co-axm1`**: `10.0.1.1/24`, `dns.nameservers = "10.0.2.5"`. Containers: `automation` (`10.0.1.11`), `bastion` (`10.0.1.10`, `wg_admin` `10.0.203.11`). OpenTofu state reconciled; `cube-server/providers.tofu` targets `https://192.168.8.10:8443`.
  - **`de-fsn1`**: `10.0.251.1/24`. Containers: `monitoring` (`10.0.251.11`), `remote` (`10.0.251.10`).
  - **`vpn-gateway`**: `eth3` removed on both sites.

---

## 2. Resolved Blockers & Final Verification (`2026-12-23`)

### Resolved — Option B Isolation Accepted (Previously Blocker 1)
- Replacing `cube`'s `enp4s0` with an unmanaged `br0` + `type = "physical"` uplink remains **explicitly rejected**.
- **Decision accepted:** Keep **Option B** (pure-VPC isolation on existing `ovn-uplink` `type = "bridge"`). Direct inbound access from `192.168.8.0/24` LAN → `10.0.1.10` (`bastion`) and legacy `reverse-proxy`/`dmz` → `management` (`10.0.1.11:8000`, `10.0.251.10:8080`) stays intentionally isolated for security until `reverse-proxy`/`dmz` migrate onto OVN and use local `incus_network_peer`. Access `bastion` out-of-band via `ssh 192.168.8.10` → `incus shell bastion` (`wg_admin` `10.0.203.11` also recovered automatically outbound over NAT).
- Neither hypervisor has `transit` static routes (`10.0.252.20` / `10.0.6.20`) — accepted under Option B during coexistence.

### Resolved — `de-fsn1-hv-01` Post-Reboot Verification (`task 4.1`)
- `sudo tail -n 20 /var/log/ovn/ovn-controller.log` showed zero `OVNSB commit failed` errors (only benign per-minute `IGMP Querier enabled without a valid IPv4 or IPv6 address` warnings). Historical `625M` log truncated.
- Both `wireguard_underlay.yml --tags verify` (`ok=15, failed=0`) and `ovn_ic.yml --tags verify` (`ok=17`/`ok=24, failed=0`) passed.
- `ping -M do -s 1332 10.0.251.10` passed (`2/2`, `0%` loss, `178 ms` steady RTT).

### Resolved — `co-axm1-hv-01` Post-Reboot Verification (`task 4.2`)
- `wg-quick@wg-ovn`, `ovn-ic`, `ovn-controller`, and `incus` all came back `active`.
- `ovn-controller.log` showed clean claims/DHCPACKs for `ovn-test-co` (`10.242.1.2`), `bastion` (`10.0.1.10`), and `automation` (`10.0.1.11`) with zero errors. Historical `1.4G` log truncated.
- `bastion` (`10.0.1.10`, `wg_admin` `10.0.203.11`) and `automation` (`10.0.1.11`) autostarted at MTU `1360`.
- Both `--tags verify` playbooks passed (`failed=0`).
- `ping -c 4 -M do -s 1332 10.0.251.10` passed (`4/4`, `0%` loss, `196.143 ms` avg, `ttl=62`).
- `ansible all -m ping --ask-vault-pass` returned **`15/20` `SUCCESS`**: all 12 `co-axm1` hosts + `de-fsn1-hv-01`, `de-fsn1-remote`, `de-fsn1-mon`. The 5 `UNREACHABLE` are the exact 5 unmigrated `de-fsn1` legacy-bridge containers (`de-fsn1-vpn-gw`, `de-fsn1-proxy`, `de-fsn1-sec`, `de-fsn1-km`, `de-fsn1-vpn`).

---

## 3. Verified Gotchas & Rules (Already Recorded in `AGENTS.md`)

1. **Always set `ipv4.nat = true`** on `type = "ovn"` networks behind a bridged `ovn-uplink` (Incus's `pstrt.ovn-uplink` only masquerades `10.240.0.0/24` / `10.241.0.0/24`, not `ipv4.routes`; OVN scopes SNAT strictly to `outport == "incus-net*-lr-lrp-ext"` so cross-site OVN-IC keeps real source IPs).
2. **Keep each OVN subnet in `ovn-uplink`'s `ipv4.routes`** (note: Incus installs `scope link`, not `via <router-ip>`).
3. **Never run `tofu destroy -target=module.networks.incus_network.<name>`** — cascades destroy to every `incus_instance` referencing the network. Use `tofu state rm` + `incus network delete` (after NICs are detached) + `tofu apply`, verifying `0 to destroy` in `tofu plan`.
4. **`incus_network_peer` does not implement `tofu import`** in `lxc/incus` `1.2.1` (`Resource Import Not Implemented`).
5. **Do not modify `bastion`'s own `eth0` in parallel** with peer creation from inside `bastion`.
6. **On `nic_ovn` instance NICs**, omit both `security.port_isolation` (use OVN ACLs in a follow-up change) and per-NIC `ipv6.address = "none"` (set on the OVN network instead — 7 unmigrated `cube-server` container `.tofu` files still carry per-NIC `ipv6.address = "none"`: `monitoring`, `reverse-proxy`, `code`, `torrent`, `dns`, `streaming`, `registry`).
7. **Keep Debian's `/etc/openvswitch/system-id.conf` authoritative** and do not declare default `network.ovn.northbound_connection` via `incus_server`.
8. **Disposable debug containers:** `ovn-test-co` and `ovn-test-de` remain on `ovn-smoke` until cleanup later.

---

## 4. Next Steps

1. Archive `ovn-workload-migration` when ready (delta specs already synced to `openspec/specs/`).
2. Propose distributed OVN Network ACLs (replacing removed `security.port_isolation`).
3. Continue migrating remaining networks onto OVN (start with `reverse-proxy`/`dmz` to restore Termix & Woodpecker via local `incus_network_peer`).
