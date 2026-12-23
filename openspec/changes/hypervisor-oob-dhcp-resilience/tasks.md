# Tasks

> **Safety reminder:** Do **not** modify configs or clear journals on `co-axm1-hv-01` until Phase 0 forensic evidence is captured. Keep `de-fsn1-hv-01` on `ifupdown` + `50-cloud-init` untouched by NetworkManager. Keep all Ansible logic inside owning roles (`roles/incus_server/`, `roles/ovn_ic/`, `roles/wireguard_underlay/`).

## 0. Phase 0 — Physical Forensic Root-Cause Audit (`co-axm1-hv-01` + `de-fsn1-hv-01`)

- [x] 0.1 **Physical state on `co-axm1-hv-01`:** photograph/record monitor output (BIOS/GRUB/`fsck`/kernel panic vs. Debian login), power LED, NIC link/activity LEDs, CapsLock/NumLock responsiveness, and BIOS settings (`Restore on AC Power Loss`, Wake-on-LAN, NIC ASPM/EEE, USB OTG support if any). *(Verified `2026-12-23` via USB tethering SSH: `cube` was booted continuously 3h+; `enp4s0` was `NO-CARRIER` while `power/control=auto`. Still verify BIOS `Restore on AC Power Loss` during Phase 3.)*
- [x] 0.2 **Capture full logs & network state BEFORE editing anything on `co-axm1-hv-01`:** *(Captured `2026-12-23`: root cause confirmed as `powertop.service` `--auto-tune` setting `power/control=auto` on `RTL8125` `10ec:8125` rev 05 `r8169` + link flap from `GL-MT6000` reboot. Recovered live with `power/control=on` + PCI unbind/bind → `2500Mb/s Full`, `0%` loss to `192.168.8.1`.)*
- [x] 0.3 **Check USB networking drivers & tethering readiness on `co-axm1-hv-01`:** *(Verified `2026-12-23`: `cdc_ether` and `rndis_host` auto-loaded and Android USB tethering `enxc2e76c54eeeb` immediately got DHCP `10.148.194.66/24` via NetworkManager.)*
- [ ] 0.4 **Read-only comparison on `de-fsn1-hv-01`:** check `systemctl is-active networking powertop`, `cat /etc/network/interfaces /etc/network/interfaces.d/50-cloud-init`, and `cat /sys/class/net/eth0/device/power/control` (do not alter `eth0`).

## 1. Phase 1 — Reconcile Root Cause & Update Design

- [x] 1.1 Document the confirmed root cause in `design.md` (distinguishing BIOS/hardware vs. `powertop` vs. NIC driver vs. NM/`ifupdown` vs. kernel oops) and finalize exact remediation parameters. *(Done `2026-12-23`.)*
- [ ] 1.2 Confirm exact NetworkManager `1.52.1-1` drop-in syntax against `man NetworkManager.conf` / `sudo NetworkManager --print-config` on `co-axm1-hv-01` after applying `80-oob-dhcp-resilience.conf` (especially `[connection-ethernet-oob-resilience]` match exclusions and `ipv4.link-local=fallback`).

## 2. Phase 2 — Declarative Role-Owned Ansible Implementation

- [x] 2.1 **`roles/incus_server/` — Universal Ethernet & USB DHCP resilience (NM hosts only):** added `defaults/main.yml`, `handlers/main.yml`, `templates/80-oob-dhcp-resilience.conf.j2`, and `tasks/oob_network.yml` (imported from `tasks/main.yml`).
- [x] 2.2 **`roles/incus_server/` + `ansible/playbooks/hypervisor.yml` — `powertop` & runtime-PM protection:** removed `powertop` install/enable from `hypervisor.yml`, added stop/disable in `oob_network.yml`, added `templates/80-network-pm-on.rules.j2`, and triggered `udevadm` immediately for PCIe Ethernet (`0x020000`) and USB network devices.
- [x] 2.3 **`roles/incus_server/` — Eliminate `ifupdown` split-brain on NM hosts:** verified `/etc/network/interfaces` on `co-axm1-hv-01` has only `lo` (clean, no conflicting Ethernet/USB stanzas).
- [x] 2.4 **`roles/incus_server/tasks/verify.yml` — Read-only verification:** imported from `tasks/main.yml` with `tags: [verify]` and `when: not ansible_check_mode`; asserts `powertop` stopped/disabled, udev rule perms, runtime `power/control=on`, NM drop-in perms, and physical/USB Ethernet not unmanaged.
- [x] 2.5 **`roles/ovn_ic/tasks/verify.yml` & `roles/wireguard_underlay/tasks/verify.yml` — Physical/USB guard assertions:** asserted neither unmanaged-device drop-in leaves `enp*`/`eno*`/`ens*`/`enx*`/`eth*`/`usb*` unmanaged.
- [ ] 2.6 Validate on `bmc@bastion`: `ansible-lint --offline ansible/playbooks/hypervisor.yml ansible/playbooks/wireguard_underlay.yml ansible/playbooks/ovn_ic.yml`, `--syntax-check`, and `--check --diff --ask-vault-pass --ask-become-pass`, then apply.

## 3. Phase 3 — Companion Router/BIOS Safeguards & Live Fault-Injection Tests

- [ ] 3.1 Add a static DHCP reservation on `GL-MT6000` for `60:cf:84:63:06:72` → `192.168.8.10` and verify BIOS `Restore on AC Power Loss = Power On`. *(Note: keep `GL-MT6000` DNS pointing to `192.168.8.10#53` once `cube` is restored and revert any temporary `1.1.1.1` fallback.)*
- [ ] 3.2 **Test 1 — Cable unplug/replug & port swap (`lan1` ↔ `lan2`):** verify `enp4s0` automatically reacquires `192.168.8.10` within seconds and SSH + `wg-ovn` + OVN recover without manual intervention.
- [ ] 3.3 **Test 2 — USB rescue hotplug:** plug in a USB-to-Ethernet adapter and/or phone with USB tethering enabled; verify it automatically receives an IP via DHCP without hijacking `enp4s0`'s default route (`metric 100` vs `600`).
- [ ] 3.4 **Test 3 — `GL-MT6000` router reboot:** reboot the router and confirm `co-axm1-hv-01` automatically reconnects with zero manual action.
- [ ] 3.5 **Test 4 — Full `co-axm1-hv-01` reboot + fleet check:** reboot `cube`, confirm `enp4s0` comes up connected, OVN/OVS/Geneve/`wg-ovn` stay `unmanaged`, `hypervisor.yml`/`wireguard_underlay.yml`/`ovn_ic.yml --tags verify` pass, and `ansible all -m ping --ask-vault-pass` returns `18/18` green.

## 4. Phase 4 — Sync & Archive

- [ ] 4.1 Sync `hypervisor-oob-resilience` into `openspec/specs/` (and update `hypervisor-nm-ovn-coexistence` if adjusted), archive `hypervisor-oob-dhcp-resilience`, and update `openspec/ROADMAP.md` (including marking the `powertop` evaluation item done if resolved here).
