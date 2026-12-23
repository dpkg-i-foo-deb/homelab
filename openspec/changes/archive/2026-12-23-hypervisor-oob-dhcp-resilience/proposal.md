# Proposal

## Why

After the GL.iNet `GL-MT6000` router rebooted on `2026-12-23`, `co-axm1-hv-01` (`cube`, `enp4s0`, MAC `60:cf:84:63:06:72`, `192.168.8.10`) became completely unreachable — even after bouncing `lan1`, performing a full server power cycle, and moving the cable from `lan1` (`2.5G`) to `lan2` (`1G`). Router diagnostics proved `carrier=1` with **`RX: 0 packets`** on both ports (`0 errors / 0 dropped`) and zero FDB/ARP/DHCP entries, meaning not a single Ethernet frame is leaving `cube`.

With no physical console currently attached, the entire on-prem site (including home LAN DNS) is stranded. This is unacceptable: hypervisor out-of-band connectivity must survive router reboots, link flaps, port changes, and power cycles automatically, and plugging in any Ethernet or USB network interface (USB-to-Ethernet adapter or phone USB tethering) must acquire an IP via DHCP as a last-resort rescue path.

## What Changes

- **Mandatory Phase 0 physical forensic audit (before changing any config or rebooting):** capture monitor/POST/LED state, previous and current boot logs (`journalctl -b -1` / `-b`), `dmesg`, `ethtool`, `nmcli`, `/etc/network/interfaces`, `/etc/NetworkManager/`, `powertop` tunables, BIOS power/WoL settings, and hardware/USB controller capabilities on `co-axm1-hv-01` (and compare `de-fsn1-hv-01` read-only).
- **Root-cause fix codified in Ansible** (exact fix finalized from Phase 0 evidence — e.g., `powertop` runtime PM / NIC sleep, `ifupdown`/`NetworkManager` conflict, `eth0` retry/DHCP config, NIC driver/EEE/ASPM quirk, `kernel.panic_on_oops`, or BIOS AC power-loss behavior).
- **Universal resilient DHCP on every physical Ethernet & USB network interface:**
  - On NetworkManager-managed hypervisors (`co-axm1-hv-01`), deploy declarative drop-in/profile configuration inside **`roles/incus_server/`** so **any** connected physical Ethernet (`enp*`, `eno*`, `ens*`, `eth*`) or USB network device (`enx*`, `usb*` — USB-to-Ethernet dongles, Android RNDIS/CDC-ECM/NCM tethering, iOS `ipheth`) automatically activates via DHCP with **infinite retries** (`autoconnect=yes`, `autoconnect-retries=0`), IPv4 link-local fallback (`169.254.x.x`) when no DHCP server answers, and safe route metrics (primary NIC preferred, USB/fallback higher metric) — while strictly keeping OVS/OVN/Geneve/Incus/WireGuard virtual interfaces unmanaged.
  - Ensure `powertop` (or udev runtime PM rules) cannot autosuspend Ethernet or USB network devices (and evaluate disabling `powertop.service` in `hypervisor.yml` if unneeded).
  - Add read-only verification (`roles/incus_server/tasks/verify.yml`) plus negative-match guard assertions in `roles/ovn_ic/tasks/verify.yml` and `roles/wireguard_underlay/tasks/verify.yml` confirming physical/USB Ethernet interfaces are never marked `unmanaged`.
  - Keep `de-fsn1-hv-01` (`ifupdown` + `50-cloud-init`, no NetworkManager) safe and undisrupted: audit its `ifupdown` resilience and `powertop` exposure without forcing NetworkManager onto Hetzner.
- **Fault-injection & recovery verification before archiving:** test cable unplug/replug, router port swap (`lan1` ↔ `lan2`), USB-Ethernet / phone USB tethering hotplug DHCP acquisition, GL.iNet router reboot, and full `cube` reboot.

### Out of Scope

- Replacing NetworkManager on `co-axm1-hv-01` or installing NetworkManager on `de-fsn1-hv-01` (preserve each host's working OOB stack).
- Resuming the paused `readme-and-architecture-diagrams` proposal (remains isolated on `feat/readme-architecture-diagrams`).
- Making live edits before Phase 0 physical forensics confirm the exact root cause of `co-axm1-hv-01`'s `RX: 0` outage.
- Creating standalone single-purpose playbooks/roles (`AGENTS.md` requires owning roles: `roles/incus_server/`, `roles/ovn_ic/`, `roles/wireguard_underlay/`).
- Resolving unrelated roadmap items (GL.iNet Ansible integration, rescue WireGuard VPN, OVN ACLs) — though a static DHCP reservation on `GL-MT6000` for `60:cf:84:63:06:72` → `192.168.8.10` is recommended as a companion router safeguard.

## Capabilities

### New Capabilities
- `hypervisor-oob-resilience`: Root-cause forensic audit, universal Ethernet and USB-network DHCP autoconnect/fallback policy (with zero interference to OVN/OVS/`wg-ovn`), NIC/USB runtime-PM protection, and fault-injection verification across managed hypervisors.

### Modified Capabilities
- *(None required yet; aligns with and preserves `hypervisor-nm-ovn-coexistence` — revisit only if Phase 0 discovers a conflict in `90-incus-ovn-unmanaged.conf` or `90-wireguard-unmanaged.conf`.)*

## Impact

- **Planned Ansible files (after Phase 0 confirms root cause):** `ansible/playbooks/hypervisor.yml`, `roles/incus_server/` (`defaults/main.yml`, `tasks/main.yml`, `tasks/oob_network.yml`, `tasks/verify.yml`, NM templates/udev rules if needed), and guard assertions in `roles/ovn_ic/tasks/verify.yml` and `roles/wireguard_underlay/tasks/verify.yml`.
- **Availability / Risk:** High priority outage prevention; strictly preserves out-of-band hypervisor access (`AGENTS.md` Rule #2) and keeps `br_netfilter` loaded.
