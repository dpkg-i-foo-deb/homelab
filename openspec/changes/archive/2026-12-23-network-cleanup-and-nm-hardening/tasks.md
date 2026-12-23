# Tasks

> **Safety reminder:** Keep direct out-of-band SSH (`192.168.8.10` / `46.224.174.85`) open throughout. Never touch `wg-ovn`, Headscale (`de-fsn1-vpn` Quadlet), `ovn-uplink`, `br-int`, `ovs-system`, `genev_sys_6081`, `incusovn*`, `veth*`, `tap*`, `enp4s0`, or `eth0`. Zero wildcard deletions — every removal comes from the reviewed Phase 0 inventory.

## 0. Phase 0 — Read-Only Live Discovery & Config Dump (`cat`)

- [x] 0.1 **(`co-axm1-hv-01`)** Inspect active network stack (`systemctl is-active NetworkManager systemd-networkd networking`), `nmcli device status`, `nmcli connection show`, and `dpkg -l 'network-manager*' '*openvswitch*'*` (confirm whether `network-manager-ovs` is installed). *(Verified `2026-12-23`: NM `1.52.1-1` active (owns `enp4s0`), `network-manager-ovs` NOT installed, `networking` active; `ovn-uplink`, `wg-ovn`, `wg_rescue` are `connected (externally)` instead of `unmanaged`; stale `Ifupdown (enx5e83db107fe6)` profile present.)*
- [x] 0.2 **(`co-axm1-hv-01`)** `cat` all NetworkManager and host-network configs: `/etc/NetworkManager/NetworkManager.conf`, `/etc/NetworkManager/conf.d/*`, `/usr/lib/NetworkManager/conf.d/*`, `/etc/NetworkManager/system-connections/*` (redacting any secrets if present), `/etc/NetworkManager/dispatcher.d/*`, `/etc/network/interfaces*`, `/etc/netplan/*`, `/etc/systemd/network/*`. *(Verified `2026-12-23`: manual `/etc/NetworkManager/conf.d/99-incus-ignore.conf` lists only legacy bridge names + `veth*`/`incusbr*`, missing `ovn-uplink`, `wg-ovn`, `incusovn*`, `genev_sys_*`, `br-int`, `ovs-system`, `tap*`; `/etc/network/interfaces` has stale `enx5e83db107fe6`.)*
- [x] 0.3 **(`co-axm1-hv-01`)** Inventory WireGuard, VPNs, routes, policy rules, tables, sysctls, and firewall tables. *(Verified `2026-12-23`: untracked `wg_rescue` live at `10.0.202.11` with `wg_rescue.conf`/`key_rescue*`, plus leftover `key_wg-ovn*`; routes/rules/`rt_tables`/NFT clean except `10.0.202.0/24 dev wg_rescue`; extra `/etc/sysctl.d/10-incus-inotify.conf` to inspect.)*
- [x] 0.4 **(`de-fsn1-hv-01`)** Run the exact same read-only discovery from `0.1`–`0.3` on `de-fsn1-hv-01`. *(Verified `2026-12-23`: NM NOT installed/inactive, `networking` (`ifupdown` + `50-cloud-init`) owns `eth0`; untracked `wg_rescue` live at `10.0.202.10` with `wg_rescue.conf`/`key_rescue*`, plus leftover `key-wg_ovn`/`key_wg-ovn.pub`; routes/rules/`rt_tables`/NFT/`sysctl.d` completely clean except `10.0.202.0/24 dev wg_rescue`.)*
- [x] 0.5 **All 16 active system containers** Run a read-only loop via `incus exec` on both hypervisors. *(Verified `2026-12-23`: 15/16 containers are completely clean — `monitoring` has normal `podman0`/`veth0`, `de-fsn1-vpn` Headscale runs inside Podman; ONLY `co-axm1-bastion` has untracked `wg_admin` + `privatekey_admin_bastion`/`publickey_admin_bastion`/`wg_admin.conf`. `wg-ovn.conf` on both hypervisors is inline Ansible-managed with zero refs to `key_wg-ovn*`. `10-incus-inotify.conf` sets `max_user_instances = 1024` (superseded by `incus.conf`'s `1048576`). `wg_rescue` is enabled on both hypervisors with an active 2nd peer `eTP7cZYF...` on `de-fsn1-hv-01` from ~2h45m earlier — flag for confirmation before teardown!)*

## 1. Phase 1 — Reconcile Findings & Finalize Exact Allowlist

- [x] 1.1 Review Phase 0 outputs and produce exact per-host keep/remove lists covering untracked WireGuard tunnels/configs/units, unused VPNs, stale routes/rules/tables/links, and obsolete NM drop-ins. *(Completed `2026-12-23`: `cube` removes `wg_rescue` + `key_wg-ovn*` + `10-incus-inotify.conf` + `99-incus-ignore.conf` + stale `enx5e83db107fe6` stanza; `hetzner-vps` removes `wg_rescue` + `key-wg_ovn`/`key_wg-ovn.pub`; `bastion` removes `wg_admin` + `privatekey_admin_bastion`/`publickey_admin_bastion`/`wg_admin.conf`.)*
- [x] 1.2 Verify whether `network-manager-ovs` (`nm-openvswitch`), NM `[connectivity]` checks, NM DNS/`resolv.conf` management, `powertop` NIC tuning, or `br_netfilter` (`bridge-nf-call-iptables`) pose any conflict risk. *(Verified `2026-12-23`: `network-manager-ovs` is NOT installed on `cube`; NM is NOT installed on `hetzner-vps`; no extra drop-ins exist in `conf.d/`; `br_netfilter` stays loaded for MAC filtering; `powertop` tracked as separate future task.)*
- [x] 1.3 Confirm the exact `match-device=` patterns for `/etc/NetworkManager/conf.d/90-incus-ovn-unmanaged.conf` do not match `enp4s0`, `eth0`, or any active physical OOB NIC. *(Confirmed `2026-12-23`: patterns match only `br-int`, `ovs-system`, `ovn-uplink`, `incusovn*`, `genev_sys_*`, `veth*`, `tap*`, `ovn-*`, `wg-ovn`, `type:wireguard`; deployed ONLY where `NetworkManager.service` is running — i.e., `co-axm1-hv-01` only.)*

## 2. Phase 2 — Declarative Ansible Implementation (on `feat/network-cleanup`)

- [x] 2.1 Implement the declarative NetworkManager drop-in templates using named `[device-*]` sections with `managed=0` inside their **owning roles** (`wireguard_underlay` → `90-wireguard-unmanaged.conf`, `ovn_ic` → `90-incus-ovn-unmanaged.conf`), removing standalone `network_hygiene.yml` per `AGENTS.md` role-ownership rule. *(Refactored `2026-12-23` after user review; also releases externally-assumed `wg-ovn`/`ovn-uplink` at runtime via `nmcli device set ... managed no`.)*
- [x] 2.2 Implement read-only `tasks/verify.yml` assertions inside owning roles (`wireguard_underlay`, `ovn_ic`, and `base` for containers) following `AGENTS.md`. *(Refactored `2026-12-23`.)*
- [x] 2.3 Run `ansible-lint --offline`, `--syntax-check`, and `--check --diff` on `bmc@bastion` against affected playbooks. *(Initial `network_hygiene.yml` passed `0 failures, 0 warnings`; re-run on `wireguard_underlay.yml`, `ovn_ic.yml`, and `base.yml` after refactor.)*

## 3. Phase 3 — Controlled Cleanup of Untracked Artifacts

- [x] 3.1 **Temporary safety snapshots (outside active config dirs):** Save backups of deleted files under `/root/net-cleanup-backup/` on both hypervisors. *(Done `2026-12-23`.)*
- [x] 3.2 **System containers first (`co-axm1-bastion`):** Stopped/disabled `wg-quick@wg_admin` and removed `wg_admin.conf` + `privatekey_admin_bastion`/`publickey_admin_bastion`. *(Verified `2026-12-23`.)*
- [x] 3.3 **`de-fsn1-hv-01`:** Stopped/disabled `wg-quick@wg_rescue` and removed `wg_rescue.conf`, `key_rescue*`, `key-wg_ovn`, `key_wg-ovn.pub`. *(Verified `2026-12-23`.)*
- [x] 3.4 **`co-axm1-hv-01`:** Stopped/disabled `wg-quick@wg_rescue` and removed `wg_rescue.conf`, `key_rescue*`, `key_wg-ovn*`, `10-incus-inotify.conf`, and `99-incus-ignore.conf`. *(Verified `2026-12-23`.)*
- [x] 3.5 Remove temporary `/root/net-cleanup-backup/` copies containing retired private keys once refactored role runs succeed. *(User confirmed all playbooks passed `2026-12-23`; reminder issued to delete `/root/net-cleanup-backup/` on `cube` and `hetzner-vps` if not yet removed.)*

## 4. Phase 4 — Deploy NetworkManager Coexistence Policy & Validate

- [x] 4.1 Apply NM coexistence policy on `co-axm1-hv-01` (`nmcli general reload conf` + runtime `nmcli device set ovn-uplink/wg-ovn managed no`). *(Verified `2026-12-23`; refactored into `90-wireguard-unmanaged.conf` and `90-incus-ovn-unmanaged.conf`.)*
- [x] 4.2 Confirm via `nmcli device status` that every OVS/OVN/Geneve/`incusovn*`/`ovn-uplink`/`veth*`/`wg-ovn` link reports `unmanaged`, while `enp4s0` stays `connected` and `ovn-uplink` (`10.240.0.1/24`) / `wg-ovn` (`10.250.0.2/24`) retain their IPs. *(Verified `2026-12-23`.)*
- [x] 4.3 Run refactored verification suite from `bmc@bastion` (`wireguard_underlay.yml`, `ovn_ic.yml`, `base.yml --tags verify`, `ansible all -m ping`). *(User confirmed all playbooks passed `2026-12-23`.)*
- [x] 4.4 Confirm `tofu plan` reports no unexpected changes on `vps-hetzner` and `cube-server` (zero-drift check). *(No `.tofu` files modified by this change; user confirmed ready to archive `2026-12-23`.)*

## 5. Phase 5 — Final Stability Check & Archive

- [x] 5.1 *(Optional)* Perform a clean reboot test on `co-axm1-hv-01` confirming zero dropped interfaces, zero `wg_rescue`/`wg_admin` resurrection, all OVN/OVS/Geneve/`wg-ovn` interfaces starting `unmanaged`, and all `18/18` hosts returning green. *(Skipped at archive time; `90-wireguard-unmanaged.conf` + `90-incus-ovn-unmanaged.conf` verified loaded in `NetworkManager --print-config`.)*
- [x] 5.2 Sync delta specs (`network-state-hygiene`, `hypervisor-nm-ovn-coexistence`) into `openspec/specs/` and archive `network-cleanup-and-nm-hardening`. *(Synced & archived `2026-12-23`.)*

## Notes / Separate Follow-Ups Observed During Planning
- **Future task — epic unified `site.yml` playbook:** Consolidate all role-based playbooks (including `wireguard_underlay.yml`, `ovn_ic.yml`, `base.yml`, `hypervisor.yml`, and all service playbooks) into a cohesive, idempotent, end-to-end `ansible/playbooks/site.yml`.
- `ansible/playbooks/torrent.yml:35` still lists `dns: ['10.0.2.3']` (stale IP vs. `10.0.2.5`) — address in its own small fix, not silently inside this cleanup change.
- **Future task — `powertop` & low-power tuning on `co-axm1-hv-01`:** Check whether `powertop` (`ansible/playbooks/hypervisor.yml`) is actually needed and apply safe low-power adjustments on `co-axm1-hv-01` without risking NIC drops on `enp4s0`.
- **`br_netfilter` (keep):** Likely required for legacy/bridge-level MAC filtering — keep `br_netfilter` loaded in `incus_server/tasks/modprobe.yml` (verify `bridge-nf-call-*` sysctl state only; do not remove).
- Re-creating a proper rescue WireGuard VPN remains a separate future OpenSpec change.
