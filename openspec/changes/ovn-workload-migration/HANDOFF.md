# Session Handoff — `ovn-workload-migration`

**Updated:** `2026-12-22T23:09Z`  
**Branch:** `feat/ovn-ic`  
**Reason for handoff:** Current session ran inside `code-server` (on `co-axm1` legacy bridge `trusted`, `10.0.0.15`), which will become isolated as additional networks migrate onto OVN. Continue from an out-of-band host (e.g., laptop/workstation with SSH to `192.168.8.10` and `46.224.174.85`, plus `incus shell bastion` access).

---

## 1. Verified Live Infrastructure State

- **`wg-ovn` underlay (`10.250.0.0/24`, UDP `51830`, MTU `1420`)**: Live and verified (`wireguard_underlay.yml --tags verify` passed prior to `de-fsn1` reboot).
- **OVN-IC fabric (`roles/ovn_ic`)**: Live and verified (`ovn_ic.yml --tags verify` passed prior to `de-fsn1` reboot). Debian's `/etc/openvswitch/system-id.conf` is authoritative (`a3ae06fc-e93b-442b-b919-595cb32bab01` on `co-axm1-hv-01`, `b4935e7d-b608-4717-b507-9a98c1b4d9f9` on `de-fsn1-hv-01`).
- **`ovn-uplink` (managed `type = "bridge"`)**:
  - `co-axm1`: `10.240.0.1/24`, `ipv4.nat = true`, `ipv4.dhcp = false`, `ipv4.ovn.ranges = "10.240.0.10-10.240.0.250"`, `ipv4.routes = "10.242.1.0/24,10.0.1.0/24"`, `ipv6.address = "none"`.
  - `de-fsn1`: `10.241.0.1/24`, `ipv4.nat = true`, `ipv4.dhcp = false`, `ipv4.ovn.ranges = "10.241.0.10-10.241.0.250"`, `ipv4.routes = "10.242.2.0/24,10.0.251.0/24"`, `ipv6.address = "none"`.
- **`ovn-smoke` (`type = "ovn"`, `ipv4.nat = true`, `bridge.mtu = "1360"`, `ipv6.address = "none"`)**:
  - `co-axm1`: `10.242.1.1/24` (`ovn-test-co` intentionally kept for debugging).
  - `de-fsn1`: `10.242.2.1/24` (`ovn-test-de` intentionally kept for debugging).
  - Verified before reboot: outbound HTTPS (`HTTP/2 200`), cross-site `ping -M do -s 1332` (`0%` loss), native source IP preserved across OVN-IC (`ovn-sbctl lflow-list` + `tcpdump`: `10.242.1.2 > 10.242.2.2`).
- **`management` (`type = "ovn"`, `ipv4.nat = true`, `bridge.mtu = "1360"`, `ipv6.address = "none"`, remote peer `ovn-ic-peer` → `ts-incus-ovn-ic-default-management`)**:
  - **`co-axm1`**: `10.0.1.1/24`, `dns.nameservers = "10.0.2.5"`, `volatile.network.ipv4.address = "10.240.0.11"`. Containers: `automation` (`10.0.1.11`), `bastion` (`10.0.1.10`, `wg_admin` `10.0.203.11`). OpenTofu state reconciled (`No changes. Your infrastructure matches the configuration.` across `ovn_uplink`, `management`, `management_remote`, `automation`, `bastion`). `cube-server/providers.tofu` updated to `https://192.168.8.10:8443` (`core.https_address = 0.0.0.0:8443`).
  - **`de-fsn1`**: `10.0.251.1/24`, `volatile.network.ipv4.address = "10.241.0.11"`. Containers: `monitoring` (`10.0.251.11`), `remote` (`10.0.251.10`). **Rebooted once**: both containers autostarted on OVN `management` (`mtu 1360`).
  - **`vpn-gateway`**: `eth3` removed on both sites (no firewall rules referenced `eth3`).
  - **Before `de-fsn1` reboot**, cross-site `ping -c 4 -M do -s 1332` passed (`0%` loss, `186 ms` avg to `10.0.251.10`, `187 ms` avg to `10.0.251.11`), outbound HTTPS returned `HTTP/2 200`, and `ansible 'de-fsn1-remote:de-fsn1-mon:co-axm1-ci:co-axm1-bastion' -m ping` returned `pong` on all 4 hosts.

---

## 2. Open Blockers & Unfinished Checks

### Blocker 1: External LAN & Legacy-Bridge Reachability to OVN Container IPs
- Managed `type = "bridge"` `ovn-uplink` installs `proto static scope link` routes (no `via <router-ip>`) for `ipv4.routes` CIDRs. OVN answers ARP for the router's external IP (`10.240.0.11` / `10.241.0.11`), **not** internal container IPs (`10.0.1.10` / `10.0.251.10`).
- **Currently broken paths:**
  1. `192.168.8.0/24` (via GL.iNet router `192.168.8.1`, static route `10.0.0.0/21 → 192.168.8.10`) → `10.0.1.10` (`bastion`): returns `From 192.168.8.10: Destination Host Unreachable`. *(Current access: `incus shell bastion` from `cube`.)*
  2. `de-fsn1-proxy` (`dmz` bridge) → `10.0.251.10:8080` (Termix): fails with `Destination Host Unreachable`. *(Temporary `ip route replace 10.0.251.0/24 via 10.241.0.11 dev ovn-uplink` proved `HTTP/1.1 200 OK` and `0.484 ms` ping; reverted by reboot.)*
  3. `co-axm1-proxy` (`reverse_proxy` bridge) → `10.0.1.11:8000` (Woodpecker): expected same behavior while `reverse-proxy` remains on a legacy bridge.
- **Explicit architectural constraint (user decision):** Do **NOT** replace `cube`'s `enp4s0` with an unmanaged `br0` + `type = "physical"` uplink (Option A rejected — `cube-server` host LAN connectivity must never be risked).
- **Decisions needed in next session:**
  - Keep **Option B** (pure VPC model on existing `ovn-uplink` `type = "bridge"`): peer internal OVN networks via `incus_network_peer type = "local"` (same-site) / `type = "remote"` (cross-site), and use `incus_network_forward`, `wg_admin`, or `incus shell` for any external-to-OVN access — **OR** evaluate whether GL.iNet / `cube` require direct routing back to `10.0.1.10` without forwards (which would mean rolling `management` back to a Linux bridge or explicitly choosing a supported routing mechanism).

### Blocker 2: Post-Reboot Verification on `de-fsn1-hv-01` (`task 4.1`)
- `monitoring` and `remote` autostarted cleanly on OVN `management` with MTU `1360`.
- `sudo grep -c "OVNSB commit failed" /var/log/ovn/ovn-controller.log` returned `7218623` (likely historical unrotated log lines from before the `system-id.conf` fix, **not yet confirmed**).
- **Run in next session:**
  ```bash
  # On hetzner-vps:
  sudo tail -n 20 /var/log/ovn/ovn-controller.log
  sudo ls -lh /var/log/ovn/ovn-controller.log

  # On bastion (via `incus shell bastion` from cube if 192.168.8.x is still blocked):
  ansible-playbook ansible/playbooks/wireguard_underlay.yml --tags verify --ask-vault-pass
  ansible-playbook ansible/playbooks/ovn_ic.yml --tags verify --ask-vault-pass
  ping -c 4 -M do -s 1332 10.0.251.10
  ```

### Pending: `co-axm1-hv-01` Reboot (`task 4.2`)
- **Not yet executed.** Run only after `de-fsn1-hv-01` verification passes and the next session confirms direct `192.168.8.10` SSH + `incus shell bastion` recovery plan.

---

## 3. Verified Gotchas & Rules (Already Recorded in `AGENTS.md`)

1. **Always set `ipv4.nat = true`** on `type = "ovn"` networks behind a bridged `ovn-uplink` (Incus's `pstrt.ovn-uplink` only masquerades `10.240.0.0/24` / `10.241.0.0/24`, not `ipv4.routes`; OVN scopes SNAT strictly to `outport == "incus-net*-lr-lrp-ext"` so cross-site OVN-IC keeps real source IPs).
2. **Keep each OVN subnet in `ovn-uplink`'s `ipv4.routes`** (note: Incus installs `scope link`, not `via <router-ip>`).
3. **Never run `tofu destroy -target=module.networks.incus_network.management`** — cascades destroy to every `incus_instance` referencing `var.management_net.name`. Use `tofu state rm` + `incus network delete` (after NICs are detached) + `tofu apply`, verifying `0 to destroy` in `tofu plan`.
4. **`incus_network_peer` does not implement `tofu import`** in `lxc/incus` `1.2.1` (`Resource Import Not Implemented`).
5. **Do not modify `bastion`'s own `eth0` in parallel** with peer creation from inside `bastion`.
6. **On `nic_ovn` instance NICs**, omit both `security.port_isolation` (use OVN ACLs in a follow-up change) and per-NIC `ipv6.address = "none"` (set on the OVN network instead — 7 unmigrated `cube-server` container `.tofu` files still carry per-NIC `ipv6.address = "none"`: `monitoring`, `reverse-proxy`, `code`, `torrent`, `dns`, `streaming`, `registry`).
7. **Keep Debian's `/etc/openvswitch/system-id.conf` authoritative** and do not declare default `network.ovn.northbound_connection` via `incus_server`.
8. **Always run `git status` and leave unrelated dirty files untouched.** (Note: `code-server` session had `code-server` edits committed/pushed on `feat/ovn-ic` — check `git status` and `git log -n 5` before starting.)
9. **Disposable debug containers:** `ovn-test-co` and `ovn-test-de` remain on `ovn-smoke` until cleanup later.

---

## 4. Suggested Next Steps for the New Session

1. Pull `feat/ovn-ic` and inspect `git status` / `git log -n 5`.
2. Finish `task 4.1`: check `sudo tail -n 20 /var/log/ovn/ovn-controller.log` on `de-fsn1-hv-01` (truncate/logrotate old spam only after confirming no live errors), run `--tags verify` on both playbooks, and verify `ping -c 4 -M do -s 1332 10.0.251.10`.
3. Resolve the Blocker 1 architectural decision (`192.168.8.0/24` LAN access to `bastion` and legacy `reverse-proxy` → `management` access) **before** migrating `reverse-proxy` or `trusted` (remember `code-server` sits on `trusted`!).
4. Run `task 4.2` (`co-axm1-hv-01` reboot test) once Blocker 1 & `4.1` are decided/verified.
5. Update and archive `ovn-workload-migration` once all tasks pass.
