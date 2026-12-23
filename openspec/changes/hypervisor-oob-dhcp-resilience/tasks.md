# Tasks

> **Safety reminder:** Do **not** modify configs or clear journals on `co-axm1-hv-01` until Phase 0 forensic evidence is captured. Keep `de-fsn1-hv-01` on `ifupdown` + `50-cloud-init` untouched by NetworkManager. Keep all Ansible logic inside owning roles (`roles/incus_server/`, `roles/ovn_ic/`, `roles/wireguard_underlay/`).

## 0. Phase 0 — Physical Forensic Root-Cause Audit (`co-axm1-hv-01` + `de-fsn1-hv-01`)

- [ ] 0.1 **Physical state on `co-axm1-hv-01`:** photograph/record monitor output (BIOS/GRUB/`fsck`/kernel panic vs. Debian login), power LED, NIC link/activity LEDs, CapsLock/NumLock responsiveness, and BIOS settings (`Restore on AC Power Loss`, Wake-on-LAN, NIC ASPM/EEE, USB OTG support if any).
- [ ] 0.2 **Capture full logs & network state BEFORE editing anything on `co-axm1-hv-01`:**
  - `sudo journalctl -b -1 --no-pager` (network/kernel/powertop/panic tail) and `sudo journalctl -b -u NetworkManager -u networking -u powertop --no-pager`
  - `ip -br link`, `ip -br addr`, `ip route`, `ethtool enp4s0`, `ethtool -k enp4s0`, `ethtool --show-eee enp4s0`
  - `nmcli device status`, `nmcli connection show`, `nmcli connection show eth0`, `sudo NetworkManager --print-config`
  - `cat /etc/network/interfaces`, `ls -la /etc/network/interfaces.d/`, `ls -la /etc/NetworkManager/conf.d/ /etc/NetworkManager/system-connections/`
  - `systemctl is-active NetworkManager networking powertop systemd-networkd`, `systemctl --failed`
  - `cat /sys/class/net/enp4s0/device/power/control`, `lspci -nnk | grep -A3 -i net`
  - Test spare Ethernet cable if Debian is booted and `enp4s0` claims `UP` with `192.168.8.10`.
- [ ] 0.3 **Check USB networking drivers & tethering readiness on `co-axm1-hv-01`:** verify `modinfo cdc_ether rndis_host cdc_ncm r8152 ax88179_178a ipheth` and whether `usbmuxd` is needed (ask user if iOS USB tethering is required in addition to Android/USB-Ethernet).
- [ ] 0.4 **Read-only comparison on `de-fsn1-hv-01`:** check `systemctl is-active networking powertop`, `cat /etc/network/interfaces /etc/network/interfaces.d/50-cloud-init`, and `cat /sys/class/net/eth0/device/power/control` (do not alter `eth0`).

## 1. Phase 1 — Reconcile Root Cause & Update Design

- [ ] 1.1 Document the confirmed root cause in `design.md` (distinguishing BIOS/hardware vs. `powertop` vs. NIC driver vs. NM/`ifupdown` vs. kernel oops) and finalize exact remediation parameters (e.g., disable vs. exclude `powertop`, keep `eth0` DHCP vs. static + router reservation, `kernel.panic_on_oops` review, `usbmuxd` decision).
- [ ] 1.2 Confirm exact NetworkManager `1.52.1-1` drop-in syntax against `man NetworkManager.conf` on `co-axm1-hv-01` before templating (especially `[connection-ethernet-resilience]` match exclusions and `ipv4.link-local=fallback`).

## 2. Phase 2 — Declarative Role-Owned Ansible Implementation

- [ ] 2.1 **`roles/incus_server/` — Universal Ethernet & USB DHCP resilience (NM hosts only):** add `tasks/oob_network.yml` (imported from `tasks/main.yml`, gated on `NetworkManager.service` running) deploying `/etc/NetworkManager/conf.d/80-oob-dhcp-resilience.conf` (`no-auto-default=`, `autoconnect=true`, `autoconnect-retries=0`, `ipv4.method=auto`, `ipv4.dhcp-timeout=2147483647`, `ipv4.link-local=fallback`, `ipv4.route-metric=600` on fallback/USB, `100` on primary `enp4s0`, excluding all OVS/OVN/Incus/WireGuard prefixes) plus handler `nmcli general reload conf`.
- [ ] 2.2 **`roles/incus_server/` + `ansible/playbooks/hypervisor.yml` — `powertop` & runtime-PM protection:** disable/remove `powertop.service` OR deploy persistent udev rule forcing `power/control="on"` for PCI Ethernet and USB network devices (per Phase 1 finding); ensure `enp4s0` / USB NICs never autosuspend.
- [ ] 2.3 **`roles/incus_server/` — Eliminate `ifupdown` split-brain on NM hosts:** verify/clean any conflicting Ethernet/USB stanzas in `/etc/network/interfaces` (never touching `de-fsn1-hv-01`).
- [ ] 2.4 **`roles/incus_server/tasks/verify.yml` — Read-only verification:** import from `tasks/main.yml` with `tags: [verify]` and `when: not ansible_check_mode`; assert NM drop-in permissions/loaded config, primary Ethernet `autoconnect=yes` + `autoconnect-retries=0`, runtime-PM `on` (or `powertop` inactive), and `de-fsn1-hv-01` `ifupdown` safety.
- [ ] 2.5 **`roles/ovn_ic/tasks/verify.yml` & `roles/wireguard_underlay/tasks/verify.yml` — Physical/USB guard assertions:** assert neither unmanaged-device drop-in matches `enp*`, `eno*`, `ens*`, `enx*`, `eth*`, or `usb*`.
- [ ] 2.6 Validate on `bmc@bastion`: `ansible-lint --offline ansible/playbooks/hypervisor.yml ansible/playbooks/wireguard_underlay.yml ansible/playbooks/ovn_ic.yml`, `--syntax-check`, and `--check --diff --ask-vault-pass --ask-become-pass`, then apply with physical console available.

## 3. Phase 3 — Companion Router/BIOS Safeguards & Live Fault-Injection Tests

- [ ] 3.1 Add a static DHCP reservation on `GL-MT6000` for `60:cf:84:63:06:72` → `192.168.8.10` and verify BIOS `Restore on AC Power Loss = Power On`. *(Note: keep `GL-MT6000` DNS pointing to `192.168.8.10#53` once `cube` is restored and revert any temporary `1.1.1.1` fallback.)*
- [ ] 3.2 **Test 1 — Cable unplug/replug & port swap (`lan1` ↔ `lan2`):** verify `enp4s0` automatically reacquires `192.168.8.10` within seconds and SSH + `wg-ovn` + OVN recover without manual intervention.
- [ ] 3.3 **Test 2 — USB rescue hotplug:** plug in a USB-to-Ethernet adapter and/or phone with USB tethering enabled; verify it automatically receives an IP via DHCP without hijacking `enp4s0`'s default route (`metric 100` vs `600`).
- [ ] 3.4 **Test 3 — `GL-MT6000` router reboot:** reboot the router and confirm `co-axm1-hv-01` automatically reconnects with zero manual action.
- [ ] 3.5 **Test 4 — Full `co-axm1-hv-01` reboot + fleet check:** reboot `cube`, confirm `enp4s0` comes up connected, OVN/OVS/Geneve/`wg-ovn` stay `unmanaged`, `hypervisor.yml`/`wireguard_underlay.yml`/`ovn_ic.yml --tags verify` pass, and `ansible all -m ping --ask-vault-pass` returns `18/18` green.

## 4. Phase 4 — Sync & Archive

- [ ] 4.1 Sync `hypervisor-oob-resilience` into `openspec/specs/` (and update `hypervisor-nm-ovn-coexistence` if adjusted), archive `hypervisor-oob-dhcp-resilience`, and update `openspec/ROADMAP.md` (including marking the `powertop` evaluation item done if resolved here).
