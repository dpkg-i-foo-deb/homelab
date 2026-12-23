# Design

## Context & Evidence Collected Before Physical Access

- **Outage (`2026-12-23`):** After rebooting the GL.iNet `GL-MT6000` router (`192.168.8.1`), `co-axm1-hv-01` (`enp4s0`, MAC `60:cf:84:63:06:72`, `192.168.8.10`) became completely unreachable.
- **Confirmed from `root@GL-MT6000`:**
  - `lan1` (`2.5G`, bridged in `br-lan`): `carrier=1`, `oper=up`, `speed=2500`, **`RX: 0 bytes, 0 packets`** (`0 errors / 0 dropped`), `TX: 560 packets` (previously `rx=2` before router reboot).
  - `lan2` (`1G`, bridged in `br-lan`, after moving cable & full server power cycle): `carrier=1`, `oper=up`, `speed=1000`, **`RX: 0 bytes, 0 packets`** (`0 errors / 0 dropped`), `TX: 89 packets`.
  - Zero FDB entries for `60:cf:84:63:06:72`, zero DHCP requests in `logread`, `192.168.8.10` `INCOMPLETE` in ARP.
  - `GL-MT6000` currently has `dhcp.@dnsmasq[0].noresolv='1'` and `server='192.168.8.10#53'`, and **no** static DHCP lease reservation was returned by `uci show dhcp | grep '60:cf:84\|192.168.8.10'`.
- **Confirmed from codebase audit:**
  - `90-wireguard-unmanaged.conf.j2` matches only `interface-name:wg-ovn;type:wireguard`.
  - `90-incus-ovn-unmanaged.conf.j2` matches only `br-int`, `ovs-system`, `ovn-uplink`, `incusovn*`, `genev_sys_*`, `veth*`, `tap*`, `ovn-*`.
  - Neither drop-in matches `enp4s0` or `enx*`, though `co-axm1-hv-01` had **not** been reboot-tested after `network-cleanup-and-nm-hardening` (task `5.1` was skipped at archive time).
  - **`ansible/playbooks/hypervisor.yml` enables `powertop.service` on boot** on both hypervisors — a prime suspect for PCIe/USB NIC runtime-PM failure after link flaps.
  - **`roles/incus_server/tasks/sysctl.yml` sets `kernel.panic_on_oops = 1` + `kernel.panic = 10`** — worth checking in boot logs/screen in case of a driver oops loop.
  - `co-axm1-hv-01` runs **both** `NetworkManager 1.52.1-1` (owning `enp4s0` via `eth0`) and `networking` (`ifupdown`). `de-fsn1-hv-01` does **not** run NetworkManager (`ifupdown` + `50-cloud-init`).

## Confirmed Root Cause (`2026-12-23`, Live Verified on `co-axm1-hv-01`)

- **`cube` had never actually lost power** (3h+ continuous uptime; same `NetworkManager[1038]` PID).
- **`powertop.service`** (`Type=oneshot`, `ExecStart=/usr/sbin/powertop --auto-tune`, `"Extend the battery life of laptop"`, enabled by `ansible/playbooks/hypervisor.yml`) ran at boot (`21:08:43 -05`) and set `/sys/class/net/enp4s0/device/power/control = auto` on the **Realtek RTL8125 2.5GbE (`10ec:8125` rev 05, `r8169` driver)**, which also has PCIe **ASPM L1 / L1.1 / L1.2** enabled.
- When `GL-MT6000` rebooted (`23:37:45`–`54`), the link flap wedged `r8169` / RTL8125 into `NO-CARRIER` (leaving the router staring at `RX: 0`).
- **Live recovery proof (zero reboot needed):** setting `power/control = on` + unbinding/rebinding `0000:04:00.0` on `r8169` immediately brought `enp4s0` back to **`2500Mb/s Full`**, `192.168.8.10/24`, `ping 192.168.8.1` `3/3` `0%` loss (`0.745 ms` avg).
- **Bonus findings:**
  - Android phone USB tethering (`enxc2e76c54eeeb`, `rndis_host`) already auto-activated via NetworkManager DHCP (`10.148.194.66/24`) — our `90-*-unmanaged.conf` drop-ins never interfered with `enp4s0` or USB!
  - `eth0` on `enp4s0` is `ipv4.method: manual` (`192.168.8.10/24`), stored in `/etc/NetworkManager/system-connections/Wired connection 1.nmconnection`.
  - `dmesg` `t=25.99s` warning is a benign `memcpy` fortify `WARNING` in kernel `6.12.122+deb13-amd64` `openvswitch` `validate_and_copy_set_tun` (no crash/panic, unrelated to `enp4s0`).

## Suspect Matrix (Resolved for `co-axm1-hv-01`)

| # | Suspect | How Phase 0 Confirms / Rules Out |
| --- | --- | --- |
| 1 | `cube` didn't finish POST/boot (BIOS/GRUB/`fsck`/kernel oops/AC power-loss = Stay Off) | HDMI monitor output, LEDs, keyboard CapsLock, BIOS power settings |
| 2 | `powertop.service` PCIe/USB runtime PM or NIC driver (`r8169`/`r8125`/`igc`) hung on carrier loss | `systemctl status powertop`, `/sys/class/net/enp4s0/device/power/control`, `dmesg`, `journalctl -b -1` |
| 3 | NetworkManager `eth0` profile gave up (`autoconnect-retries`, static vs DHCP, `no-auto-default`, or `ifupdown` conflict) | `nmcli connection show eth0`, `cat /etc/NetworkManager/NetworkManager.conf`, `cat /etc/network/interfaces`, `journalctl -u NetworkManager` |
| 4 | Hardware fault (bad Ethernet cable, bad NIC port) | `ip link`, `ethtool`, spare cable test once Debian login is confirmed |
| 5 | Unexpected systemd ordering/hang blocking boot before network | `systemd-analyze blame`, `systemctl --failed`, `journalctl -b` |

## Goals / Non-Goals

- **Goals:**
  - Identify and fix the exact root cause of `co-axm1-hv-01`'s outage permanently in IaC.
  - Guarantee any connected physical Ethernet or USB network interface automatically gets an IP via DHCP (with infinite retries and `169.254.x.x` link-local fallback) without breaking OVN/OVS/`wg-ovn`.
  - Protect PCIe Ethernet and USB network devices from `powertop`/runtime-PM sleep.
  - Keep all logic inside owning roles (`roles/incus_server/`, plus guard assertions in `roles/ovn_ic/` and `roles/wireguard_underlay/`).
- **Non-Goals:**
  - Replacing `ifupdown` on `de-fsn1-hv-01`, modifying OVN/WireGuard topology, or building standalone single-purpose playbooks.

## Technical Design

### 1. Universal Ethernet & USB DHCP Policy (NetworkManager hosts, inside `roles/incus_server/`)
Deploy declarative drop-in `/etc/NetworkManager/conf.d/80-oob-dhcp-resilience.conf` (only where `NetworkManager.service` is active — i.e., `co-axm1-hv-01` and future NM hosts):
- Clear `no-auto-default=` (allow NM to auto-create default DHCP profiles on any new Ethernet/USB NIC).
- Set `autoconnect-retries-default=0` in `[main]` *(official global key per `NetworkManager.conf(5)` — applies to every profile whose `connection.autoconnect-retries` is `-1`, including `eth0` and auto-created Ethernet/USB wired connections; `connection.autoconnect-retries` is **not** valid inside `[connection-*]` sections)*.
- Set supported `[connection]` defaults scoped strictly to Ethernet (`[connection-ethernet-oob-resilience]` with `match-device=type:ethernet,except:interface-name:br-int,except:interface-name:ovs-system,except:interface-name:ovn-uplink,except:interface-name:incusovn*,except:interface-name:genev_sys_*,except:interface-name:veth*,except:interface-name:tap*,except:interface-name:ovn-*,except:interface-name:wg-*`):
  - `ipv4.dhcp-timeout=2147483647` *(never abandon DHCP transaction)*
  - `ipv4.link-local=4` *(numeric `NM_SETTING_IP4_LL_FALLBACK`, added in NM 1.52 — dynamically assigns `169.254.x.x` only when no DHCP/other IPv4 address is present; `NetworkManager.conf(5)` requires numeric enum values in `[connection]` sections)*
  - `ipv4.route-metric=600` *(fallback metric so USB/secondary NICs never hijack the primary NIC's default route)*
  - *(Omitted `ipv4.may-fail` — not a valid key in `NetworkManager.conf` `[connection]` sections.)*
- Gate hardware udev runtime-PM rules (`80-network-pm-on.rules`) and runtime `power/control == 'on'` verification strictly to bare-metal hosts (`ansible_facts.virtualization_role != 'guest'`), removing the rule on virtualized VPS guests such as `de-fsn1-hv-01` while still disabling `powertop.service` everywhere.
- **Primary interface (`enp4s0` on `co-axm1-hv-01`):** declared in `host_vars/co-axm1-hv-01/vars.yml` via `incus_oob_primary_interfaces: [enp4s0]` and pinned directly on the active NetworkManager connection profile to `ipv4.route-metric={{ incus_oob_primary_route_metric }}` (`100`) by `roles/incus_server/tasks/oob_primary_metric.yml` using `nmcli connection modify` + `nmcli device reapply` (zero link drop). The earlier `[connection-ethernet-oob-primary]` conf default was removed after live testing showed `enp4s0` stayed at `600` even after `nmcli device reapply`; setting the metric directly on the profile overrides the fallback `600` cleanly. `autoconnect-retries-default=0` in `[main]` still applies automatically because the profile uses `-1`. A static DHCP reservation on `GL-MT6000` was intentionally declined to keep future MAC randomization viable; `enp4s0` retains its manual `192.168.8.10/24` NM profile.
- **Important distinction on "USB devices assigning an IP":**
  - **Host-side USB networking (works on every x86 server):** plugging in a **USB-to-Ethernet adapter** (`r8152`, `ax88179_178a`) or a **smartphone with USB tethering enabled** (Android `rndis_host` / `cdc_ether` / `cdc_ncm`, iOS `ipheth` + optional `usbmuxd`) presents a standard Ethernet interface (`enx*`/`usb*`). With the rule above, it automatically requests and receives an IP via DHCP immediately on hotplug.
  - **USB-device gadget mode (`g_ether` / `libcomposite`):** only possible if the motherboard exposes a dual-role USB OTG/device controller (rare on x86). Check hardware capability in Phase 0 and only pursue if the board actually supports it.

### 2. `ifupdown` Conflict & `powertop` Protection
- **Eliminate `ifupdown` split-brain on `co-axm1-hv-01`:** verify `/etc/network/interfaces` and `/etc/network/interfaces.d/` contain zero stale stanzas for physical/USB Ethernet interfaces managed by NetworkManager, and check `[ifupdown] managed=` in `NetworkManager.conf`.
- **`powertop` & runtime-PM hardening:** based on Phase 0 evidence, either remove/disable `powertop.service` in `ansible/playbooks/hypervisor.yml` (recommended if power savings are negligible on `co-axm1-hv-01` — already tracked as a roadmap question) **or** deploy a persistent udev rule forcing `ATTR{power/control}="on"` for PCI network controllers (`0x020000`) and USB network adapters (`bInterfaceClass` `02`/`e0` or `cdc_ether`/`rndis_host`/`r8152`/`ax88179_178a`/`ipheth`).
- **Kernel oops safety check:** review whether `kernel.panic_on_oops = 1` in `roles/incus_server/tasks/sysctl.yml` contributed to any outage; keep or adjust only based on Phase 0 log evidence.

### 3. Role-Owned Verification (`AGENTS.md` Rule)
- **`roles/incus_server/tasks/verify.yml`** (imported from `tasks/main.yml`, `tags: [verify]`, `when: not ansible_check_mode`):
  - On NM hosts: verify `80-oob-dhcp-resilience.conf` exists (`root:root`, `0644`), `no-auto-default` is not blocking Ethernet, active primary Ethernet connection has `autoconnect=yes` and `autoconnect-retries=0`, no stale `/etc/network/interfaces` Ethernet stanzas conflict with NM, and `power/control` is `on` for active Ethernet/USB NICs (or `powertop` is disabled).
  - On `ifupdown` hosts (`de-fsn1-hv-01`): read-only check confirming `eth0` stays managed by `ifupdown` (`50-cloud-init`) and NetworkManager is not unexpectedly taking over.
- **Guard assertions in `roles/ovn_ic/tasks/verify.yml` and `roles/wireguard_underlay/tasks/verify.yml`:** confirm neither role's unmanaged-device drop-in matches physical/USB Ethernet names (`enp*`, `eno*`, `ens*`, `enx*`, `eth*`, `usb*`).

### 4. Companion Non-Ansible Safeguards (Documented in Phase 3)
- Add a **static DHCP reservation** on `GL-MT6000` for `60:cf:84:63:06:72` → `192.168.8.10` (and keep GL.iNet fallback DNS strategy in mind so a `cube` outage doesn't take down home LAN DNS if desired).
- Verify BIOS **`Restore on AC Power Loss` = `Power On`** and check Wake-on-LAN / fast-boot / NIC ASPM/EEE settings.

## Risks & Mitigations

| Risk | Mitigation |
| --- | --- |
| Wildcard `type:ethernet` NM rule grabs `veth*`/`incusovn*`/`tap*` | `90-incus-ovn-unmanaged.conf` sets `managed=0` AND `80-oob-dhcp-resilience.conf` explicitly excludes all OVS/OVN/Incus/WireGuard prefixes. |
| Plugging a rescue USB NIC hijacks default route / breaks `wg-ovn` | Assign higher `ipv4.route-metric=600` to fallback/USB profiles vs `100` on primary `enp4s0`. |
| Changing NM configs remotely drops `enp4s0` | Test locally with physical console / backup file and verify via `nmcli --check` / `NetworkManager --print-config` before restarting or rebooting. |
| Breaking `de-fsn1-hv-01` (Hetzner VPS) | Strictly gate NM tasks behind `NetworkManager.service` running; never install or start NM on `de-fsn1-hv-01`. |
| Missing `usbmuxd` or kernel USB-NIC driver on Debian Trixie | Audit loaded/available kernel modules (`modinfo`) during Phase 0 and install only minimal needed packages (`usbmuxd` optional if iOS tethering is used). |
