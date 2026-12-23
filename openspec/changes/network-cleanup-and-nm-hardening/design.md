# Design

## Context

Observed repository facts (verified in `feat/network-cleanup` / `1e933c3`):

- **Zero NetworkManager configs exist in the repository:** Full-repo `rg` searches across `ansible/`, `infra/`, and `scripts/` found **zero** references to `NetworkManager`, `nmcli`, `unmanaged-devices`, `/etc/NetworkManager`, `/etc/iproute2/rt_tables`, `/etc/systemd/network`, `/etc/netplan`, or `/etc/network/interfaces`. Therefore, every rule created for the former Linux bridges lives **only on the live hypervisors** and must be inspected (`cat`) before designing exact removals.
- **Only one WireGuard tunnel is tracked in Ansible:**
  - `ansible/inventory/production/group_vars/wireguard_underlay.yml` defines `wg_interface: wg-ovn`, `wg_port: 51830`, `wg_subnet: 10.250.0.0/24`, `wg_mtu: 1420`, `wg_hub_host: de-fsn1-hv-01`.
  - `ansible/inventory/production/host_vars/` tracks only `co-axm1-hv-01` and `de-fsn1-hv-01`.
  - `roles/wireguard_underlay/defaults/main.yml` writes `/etc/sysctl.d/90-wireguard-underlay.conf`.
  - **Zero** WireGuard tunnels are tracked on any system container.
- **Only one VPN service is tracked in Ansible:** Headscale (`de-fsn1-vpn`, `ansible/playbooks/vpn.yml`, Quadlet `docker.io/headscale/headscale:stable`, `host_network: true`).
- **Known untracked live artifacts already spotted during `linux-bridge-2-ovn`:**
  - `wg_rescue` interface visible in `incus network list` on **both** `co-axm1-hv-01` and `de-fsn1-hv-01`.
  - `wg_admin` (`10.0.203.11`) active inside `co-axm1-bastion` (previously peered with retired `vpn-gateway`).
- **Tracked host-level sysctl/module files (keep intact):**
  - `roles/incus_server/tasks/sysctl.yml`: `/etc/sysctl.d/incus.conf`, `/etc/sysctl.d/99-network-tuning.conf`.
  - `roles/base/tasks/ip_forward.yml`: `/etc/sysctl.d/net.conf` (`net.ipv4.ip_forward=1`, `net.ipv6.conf.all.forwarding=1`).
  - `roles/incus_server/tasks/modprobe.yml`: `br_netfilter`, `wireguard` (persistent).
  - `roles/wireguard_underlay/`: `/etc/wireguard/wg-ovn.conf` (`0600`), `wg-quick@wg-ovn.service`, `/etc/sysctl.d/90-wireguard-underlay.conf`.
- **Expected live OVS/OVN/Incus interfaces (owned by OVS/OVN/Incus — never delete):**
  - `co-axm1-hv-01`: `enp4s0` (`192.168.8.10`, OOB physical), `lo`, `wg-ovn`, `ovn-uplink`, `br-int`, `ovs-system`, `genev_sys_6081`, `incusovn*`, `veth*`, `tap*`.
  - `de-fsn1-hv-01`: `eth0` (`46.224.174.85`, OOB physical), `lo`, `wg-ovn`, `ovn-uplink`, `br-int`, `ovs-system`, `genev_sys_6081`, `incusovn*`, `veth*`, `tap*`.
- **Active inventory:** 18 hosts total (`11` in `site_co_axm1`, `7` in `site_de_fsn1`; 2 hypervisors + 16 system containers).
- **Important limitation of this remote VM:** No SSH access to the live hypervisors/containers exists here, and `ansible-*` / `tofu` / `openspec` CLIs are absent. Live Phase 0 discovery runs on the hosts via the user and is recorded before Phase 2/3 implementation.

## Goals / Non-Goals

**Goals:**
- Capture and archive the exact live networking and NetworkManager state (`cat` of all configs, profiles, routes, rules, tables, WireGuard units, VPN packages/services, firewall tables) across both hypervisors and all 16 containers.
- Remove every untracked WireGuard interface/config, unused VPN package/service, stale static route, `ip rule`, custom routing table, leftover bridge/link, and obsolete NetworkManager Linux-bridge rule while strictly preserving `wg-ovn`, Headscale (`de-fsn1-vpn`), OVS/OVN/Incus interfaces, and out-of-band hypervisor SSH (`192.168.8.10`, `46.224.174.85`).
- Establish a declarative, composable, reboot- and reload-safe NetworkManager coexistence configuration (where NetworkManager is installed/active) so NM never touches OVN/OVS/Geneve/`incusovn*`/`ovn-uplink`/`veth*`/`tap*`/`wg-ovn`.
- Add read-only `tasks/verify.yml` checks (following `AGENTS.md`) to prevent future drift without risking destructive runs during `--check` or `--tags verify`.

**Non-Goals:**
- Re-creating the rescue WireGuard VPN (separate future OpenSpec change).
- Changing `enp4s0` (`192.168.8.10`) or `eth0` (`46.224.174.85`) addressing, gateways, or replacing `enp4s0` with `br0`.
- Disabling or uninstalling NetworkManager blindly on a host where NM actively manages the physical OOB interface (`enp4s0` or `eth0`).
- Modifying Headscale (`de-fsn1-vpn`), OVN-IC peering, `ovn-uplink`, or container workloads.
- Fixing unrelated findings unless approved separately (e.g., `torrent.yml:35` stale `10.0.2.3`, `powertop` NIC powersave tuning, `br_netfilter` review).

## Decisions

### 1. Mandatory Read-Only Discovery Gate Before Any Deletion (Phase 0)
Because all NetworkManager bridge rules and legacy WireGuard/route artifacts are outside Git, **no deletion or NM config edit happens until Phase 0 outputs are captured and reviewed**. Each host inspection is strictly read-only and covers:
- **Network stack ownership:** `systemctl is-active NetworkManager systemd-networkd networking` (Debian `ifupdown`), `nmcli device status` / `nmcli connection show` (if installed), `networkctl list` (if active), `/etc/network/interfaces*`, `/etc/netplan/*`, `/etc/systemd/network/*`.
- **NetworkManager files (exact `cat`):** `/etc/NetworkManager/NetworkManager.conf`, `/etc/NetworkManager/conf.d/*`, `/usr/lib/NetworkManager/conf.d/*`, `/etc/NetworkManager/system-connections/*`, `/etc/NetworkManager/dispatcher.d/*`.
- **WireGuard & VPN inventory:** `ls -la /etc/wireguard/`, `systemctl list-unit-files '*wg*' '*wireguard*' '*openvpn*' '*tailscale*' '*headscale*' '*strongswan*' '*ipsec*'`, `wg show interfaces`, `ip -d link show`.
- **Routes, policy rules & tables:** `ip -4 route show table all`, `ip -6 route show table all`, `ip rule show`, `cat /etc/iproute2/rt_tables`, `ls -la /etc/iproute2/rt_tables.d/`.
- **Firewall & coexistence checks:** `sudo nft list tables` (confirm no stale manual `inet ovn_ingress` or legacy VPN/bridge tables remain alongside Incus's tables), `ls -la /etc/sysctl.d/`, `sysctl net.bridge.bridge-nf-call-iptables net.ipv4.conf.all.rp_filter net.ipv4.conf.default.rp_filter 2>/dev/null || true`.
- **All 16 containers (summary loop via `incus exec` on each hypervisor):** `ip -br link`, `ip route show table all`, `ip rule show`, `ls -la /etc/wireguard/ 2>/dev/null`, `systemctl list-units '*wg*' '*vpn*' '*tailscale*' '*openvpn*'`.

### 2. Source-of-Truth Allowlist (Keep vs. Remove)
| Layer | Allowed / Keep (Tracked in Git) | Remove if Found (Untracked / Legacy) |
| :--- | :--- | :--- |
| Hypervisor WireGuard | `wg-ovn` (`/etc/wireguard/wg-ovn.conf`, `wg-quick@wg-ovn.service`) | `wg_rescue`, any other `wg*` interface, config, key, or `wg-quick@*` unit |
| Container WireGuard | *(none)* | `wg_admin` on `co-axm1-bastion`, any other `wg*` interface/config/unit |
| VPN services | Headscale container on `de-fsn1-vpn` (`ansible/playbooks/vpn.yml`) | Any unused host-level `openvpn`, `tailscaled`, `wg-quick@*`, `strongswan`, legacy VPN packages/configs |
| Virtual links & bridges | `ovn-uplink`, `br-int`, `ovs-system`, `genev_sys_6081`, `incusovn*`, `veth*`, `tap*`, Podman/rootless container links inside containers | Any leftover legacy Linux bridge, dummy/tun/tap/wg interface, orphaned `ip link` |
| Static routes / rules / tables | Kernel-connected routes, DHCP/default routes, `ovn-uplink` `ipv4.routes` (`scope link`), `wg-ovn` `10.250.0.0/24` routes, default `rt_tables` (`0`/`253`/`254`/`255`) | Any manual/untracked static route (especially to retired `10.0.6.0/24`, `10.0.252.0/24`, `10.0.200.0/22`), leftover `ip rule`, or custom `rt_tables` entries |
| NetworkManager configs | Active profile(s) for physical OOB NIC (if NM manages it) + single declarative `90-incus-ovn-unmanaged.conf` | Any obsolete `unmanaged-devices` drop-in or profile referencing retired Linux bridges (`trusted`, `dns`, `monitoring`, `reverse_proxy`, `dmz`, `transit`, `torrent`, `untrusted`, `management`, `incusbr0`) or retired `wg_*` tunnels |

*(Note: Verify `wg_rescue` and `wg_admin` have zero remaining active emergency dependency before teardown — both were already flagged by the operator for cleanup and future proper rescue-VPN redesign.)*

### 3. Research Findings: Why NetworkManager Causes OVN Flimsiness & How to Prevent It
Based on NetworkManager documentation (`NetworkManager.conf(5)` / Red Hat Networking Guide / `nm-openvswitch(7)` / ArchWiki WireGuard):

1. **Failure modes when NetworkManager sees OVS/OVN/Incus/WireGuard interfaces:**
   - **Device takeover & state flapping:** If NM attempts to manage dynamically created `veth*`, `incusovn*`, `ovn-uplink`, `br-int`, `ovs-system`, or `genev_sys_*` links, it can alter link UP/DOWN state, overwrite MTU (breaking the critical `1360` Geneve-over-WireGuard path!), trigger unsolicited DHCPv4/IPv6 SLAAC/DAD, or inject competing routes/metrics.
   - **`nm-openvswitch` direct OVSDB contention:** When `nm-openvswitch` is installed, NM speaks directly to OVSDB via Unix socket. It must **never** manage Incus/OVN-owned bridges (`br-int`, `ovs-system`) or patch ports.
   - **`wg-quick` vs. NM route/DNS reset:** `wg-quick@wg-ovn` configures the kernel interface, `1420` MTU, and `AllowedIPs` routes directly. If NM manages `wg-ovn`, it can periodically reset routes or interfere with `systemd-resolved` / DNS priority.
   - **The `[keyfile] unmanaged-devices=` overwrite trap:** In `NetworkManager.conf(5)`, multiple `[keyfile]` `unmanaged-devices=` entries across drop-in files do **NOT** merge — the lexicographically last file silently replaces earlier files (including distro defaults in `/usr/lib/NetworkManager/conf.d/`!).
   - **Named `[device-*]` sections compose cleanly:** Using distinct `[device-...]` sections with `match-device=` and `managed=0` avoids clobbering distro defaults or other drop-ins, and makes rules self-documenting.

2. **Recommended declarative drop-in (`/etc/NetworkManager/conf.d/90-incus-ovn-unmanaged.conf`) — deployed ONLY on hypervisors where NetworkManager is installed/active (and reconciled against Phase 0 findings):**
   ```ini
   # Managed by Ansible — do not edit manually.
   # Keep NetworkManager completely away from OVS, OVN, Geneve, Incus uplinks,
   # container veth/tap links, and wg-quick-managed WireGuard interfaces.
   # Uses named [device-*] sections so distro [keyfile] rules are never clobbered.

   [device-incus-ovn-bridges]
   match-device=interface-name:br-int;interface-name:ovs-system;interface-name:ovn-uplink;interface-name:incusovn*
   managed=0

   [device-incus-ovn-tunnels-ports]
   match-device=interface-name:genev_sys_*;interface-name:veth*;interface-name:tap*;interface-name:ovn-*
   managed=0

   [device-wireguard-wg-quick]
   match-device=interface-name:wg-ovn;type:wireguard
   managed=0
   ```
   - **Safety check:** None of these match patterns can match `enp4s0`, `eth0`, `ens*`, `eno*`, or `lo`.
   - **Reload without reboot:** `nmcli general reload conf` (NOT `systemctl restart NetworkManager` unless confirmed safe, and always run with out-of-band confirmation — verify `nmcli device status` shows every OVN/OVS/`wg-ovn` interface as `unmanaged` while `enp4s0`/`eth0` stays `connected` or owned by its original daemon).
   - **Bonus check — `nm-openvswitch` & `connectivity` checks:** In Phase 0, check whether `network-manager-ovs` / `nm-openvswitch` is installed (consider avoiding/removing if unused) and check `[connectivity]` URI / `dns=` handling so NM doesn't toggle routes or rewrite `/etc/resolv.conf` unexpectedly.
   - **Bonus check — `powertop` & `br_netfilter`:** Confirm in Phase 0 whether `powertop` affects `enp4s0`/`eth0` power management or whether `bridge-nf-call-iptables` is unexpectedly filtering bridged `ovn-uplink` frames (note: check only — do not change blindly without evidence).
   - **Bonus check — `systemd-networkd` / `ifupdown`:** If a hypervisor does **not** use NetworkManager (e.g., Hetzner Debian `ifupdown` or `systemd-networkd`), skip deploying `/etc/NetworkManager/conf.d/` there and record which daemon owns `eth0` instead.

### 4. Ansible Structure & Read-Only Verification (`AGENTS.md` Convention)
- **Keep cleanup explicit and gated:** Separate one-time/audit removal of untracked artifacts from steady-state enforcement:
  - Phase 3 executes exact reviewed removals (stopping/disabling `wg-quick@wg_rescue`, `wg-quick@wg_admin`, deleting exact verified leftover configs/routes/tables/NM drop-ins) **with zero wildcards** and out-of-band access preserved.
  - Phase 4 adds declarative steady-state management + read-only `tasks/verify.yml` (`tags: [verify]`, `when: not ansible_check_mode`, native modules where possible, `argv:` + `changed_when: false` + `check_mode: false` on any `command` fallback):
    - **Hypervisors (`incus_server` or new `network_hygiene` role):**
      - Assert only `wg-ovn.conf` exists in `/etc/wireguard/` (and only `wg-ovn` appears in `wg show interfaces`).
      - Assert no legacy `wg_rescue` / `wg_admin` systemd units or interfaces remain.
      - Assert no routes to retired subnets (`10.0.6.0/24`, `10.0.252.0/24`, `10.0.200.0/22`) exist in `ip route show table all`.
      - When NetworkManager is active: template `/etc/NetworkManager/conf.d/90-incus-ovn-unmanaged.conf` and verify via `nmcli -t -f DEVICE,STATE device status` that `br-int`, `ovs-system`, `ovn-uplink`, `genev_sys_6081`, `incusovn*`, `veth*`, and `wg-ovn` are all `unmanaged` (and that the OOB physical interface state is unchanged).
    - **System containers (`base` or `network_hygiene` role):**
      - Assert `/etc/wireguard/` is absent or empty and `wg show interfaces` (if `wg` installed) returns empty.
      - Assert no routes to retired subnets (`10.0.6.0/24`, `10.0.252.0/24`, `10.0.200.0/22`) remain.
      - Assert no unused host-level VPN daemons are active (`de-fsn1-vpn` Headscale runs in Podman Quadlet, unaffected).

## Risks / Trade-offs

- **[Risk] Losing out-of-band SSH (`192.168.8.10` / `46.224.174.85`) when modifying NetworkManager or deleting routes** → Mitigation: Phase 0 confirms which daemon owns `enp4s0`/`eth0`; `90-incus-ovn-unmanaged.conf` never matches physical NICs; reload via `nmcli general reload conf` (no service restart/reboot required) and apply one hypervisor at a time.
- **[Risk] Accidentally removing an interface owned by OVS/OVN/Incus or `wg-ovn`** → Mitigation: Explicit allowlist in Section 2; zero wildcard deletions; Phase 1 human review of exact Phase 0 inventory before any removal.
- **[Risk] Accidentally breaking `de-fsn1-vpn` (Headscale) or container Podman networking** → Mitigation: Exclude `de-fsn1-vpn` Quadlet Headscale service and rootless Podman interfaces from cleanup assertions.
- **[Risk] `NetworkManager` `[keyfile] unmanaged-devices=` silently clobbering distro defaults or existing rules** → Mitigation: Inspect all existing `/etc/NetworkManager/conf.d/*` and `/usr/lib/NetworkManager/conf.d/*` files in Phase 0, retire obsolete bridge files, and use named `[device-*]` sections with `managed=0`.
- **[Risk] Hidden dependency on `wg_rescue` or `wg_admin`** → Mitigation: Confirm zero active handshakes or needed access paths in Phase 0 before removing (user already approved decommissioning `wg_admin`/`wg_rescue` in favor of a future properly designed rescue VPN).
- **[Risk] Tools unavailable in this remote VM** → Mitigation: Run all live discovery/apply/validation commands on `bmc@cube`, `bmc@hetzner-vps`, and `bmc@bastion`, and keep static checks (`ansible-lint`, `--syntax-check`, `--check --diff`) on `bastion`.

## Rollback Plan

- Before modifying or deleting any file on either hypervisor/container in Phase 3, record a read-only snapshot (or temporary backup outside `/etc/NetworkManager/conf.d/` and `/etc/wireguard/`, cleaned up after verification passes — never commit private keys to Git!).
- If `nmcli general reload conf` causes unexpected state on any interface, remove `/etc/NetworkManager/conf.d/90-incus-ovn-unmanaged.conf`, restore the backed-up drop-in(s), and run `nmcli general reload conf`.
- If removing a tunnel or route disrupts connectivity unexpectedly, re-enable that specific `wg-quick@` unit from its temporary backup (while keeping out-of-band SSH intact) and investigate before re-attempting.

## Migration Plan

1. **Phase 0:** Execute read-only discovery across `co-axm1-hv-01`, `de-fsn1-hv-01`, and all 16 containers; capture every NM file (`cat`), WG config/unit, VPN service, route, rule, routing table, and firewall table.
2. **Phase 1:** Reconcile findings into exact per-host keep/remove lists and verify `90-incus-ovn-unmanaged.conf` patterns against live `nmcli device status` and existing drop-ins.
3. **Phase 2:** Implement declarative Ansible role/tasks + NM drop-in template + read-only `tasks/verify.yml` on `feat/network-cleanup`; run `ansible-lint` and `--syntax-check` / `--check --diff` on `bastion`.
4. **Phase 3:** Remove verified untracked artifacts one host group at a time (containers first, then `de-fsn1-hv-01`, then `co-axm1-hv-01`), keeping `wg-ovn`, Headscale, OVS/OVN/Incus, and OOB SSH healthy.
5. **Phase 4:** Apply the declarative NM coexistence config (`nmcli general reload conf`), confirm `unmanaged` state for every OVN/OVS/Geneve/`veth*`/`wg-ovn` link, and verify `wireguard_underlay.yml --tags verify`, `ovn_ic.yml --tags verify`, `ansible all -m ping` (`18/18`), Termix, and full-MTU cross-site ping (`0%` loss).
6. **Phase 5:** Optional reboot test on `co-axm1-hv-01` (if desired) to confirm clean persistence without drift, then sync delta specs and archive `network-cleanup-and-nm-hardening`.
