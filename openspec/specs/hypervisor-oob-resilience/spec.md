# hypervisor-oob-resilience Specification

## Purpose

Ensures managed hypervisors (`co-axm1-hv-01`, `de-fsn1-hv-01`, and future hosts) never become stranded offline after router reboots, link flaps, port swaps, or power cycles: mandates a full physical forensic root-cause audit first, guarantees automatic DHCP (with infinite retry and link-local fallback) on every connected physical Ethernet and USB network interface without disrupting OVN/OVS/`wg-ovn`, pins declared primary uplinks ahead of fallback USB rescue interfaces, protects bare-metal NICs and USB network adapters from power-management suspension, and verifies recovery through role-owned assertions and live fault-injection tests.

## Requirements

### Requirement: Mandatory physical forensic root-cause audit precedes remediation
Before changing network settings, disabling services, or wiping boot logs on `co-axm1-hv-01`, operators SHALL capture a complete forensic snapshot explaining why `enp4s0` emitted `0` frames on both `lan1` (`2.5G`) and `lan2` (`1G`) after the `GL-MT6000` reboot and full server power cycle.

#### Scenario: Forensic snapshot identifies exact failure mode before fixes apply
- **WHEN** physical access to `co-axm1-hv-01` is restored
- **THEN** display/POST/LED state, BIOS AC power-loss & WoL settings, `journalctl -b -1` and `-b` (NetworkManager, kernel, `powertop`, `ifupdown`), `dmesg` NIC driver messages, `ethtool` link/EEE/WoL state, `/etc/network/interfaces`, `/etc/NetworkManager/**`, `nmcli` profiles, and active `powertop` runtime-PM tunables are saved and mapped to the exact root cause before any remediation edit is applied

### Requirement: Every connected physical or USB Ethernet interface automatically acquires an IP via DHCP
Every NetworkManager-managed hypervisor (and any future managed host running NetworkManager) SHALL automatically bring up any connected physical Ethernet (`enp*`, `eno*`, `ens*`, `eth*`) or USB network interface (`enx*`, `usb*` — USB-to-Ethernet adapters, Android RNDIS/CDC-ECM/NCM tethering, iOS `ipheth`) using DHCP with infinite retries and link-local fallback, without interfering with OVN/OVS/Geneve/Incus/WireGuard virtual interfaces.

#### Scenario: Ethernet interfaces retry DHCP indefinitely across router reboots and port swaps
- **WHEN** a router reboots, an Ethernet cable is unplugged/replugged, or the cable moves to another switch port or physical NIC on `co-axm1-hv-01`
- **THEN** NetworkManager keeps the interface managed, uses `autoconnect-retries-default=0` (infinite retry in `[main]`), `ipv4.dhcp-timeout=2147483647`, and `ipv4.link-local=4` (numeric `NM_SETTING_IP4_LL_FALLBACK`, assigning `169.254.x.x` only when no other IPv4 address is present), automatically reacquiring connectivity once the router responds

#### Scenario: Primary uplink keeps the default route while USB rescue adapters use fallback metric 600
- **WHEN** a hypervisor declares `incus_oob_primary_interfaces` (e.g., `[enp4s0]` on `co-axm1-hv-01`) and a USB-to-Ethernet adapter or tethered phone is attached
- **THEN** the role sets `ipv4.route-metric=100` on each declared primary uplink's active NetworkManager profile (applied with `nmcli device reapply`, no link drop) while secondary/USB Ethernet inherits fallback `600` from `80-oob-dhcp-resilience.conf` so rescue interfaces never hijack the default route

#### Scenario: USB Ethernet dongles and phone USB tethering act as automatic last-resort rescue paths
- **WHEN** a USB-to-Ethernet adapter or a USB-tethered phone (`cdc_ether`, `rndis_host`, `cdc_ncm`, `r8152`, `ax88179_178a`, or `ipheth`) is plugged into a managed hypervisor
- **THEN** the interface is automatically recognized, managed by NetworkManager, granted an IP via DHCP without manual console commands, and assigned fallback route metric `600` so it provides rescue access without hijacking production default routing

#### Scenario: Universal Ethernet/USB rules never touch OVN, OVS, Incus, or WireGuard devices
- **WHEN** the universal DHCP policy is deployed alongside `roles/ovn_ic` and `roles/wireguard_underlay`
- **THEN** `br-int`, `ovs-system`, `ovn-uplink`, `incusovn*`, `genev_sys_*`, `veth*`, `tap*`, `ovn-*`, and `wg-ovn` remain strictly `unmanaged`, and no wildcard `managed=0` rule matches physical or USB Ethernet interfaces (`enp*`, `eno*`, `ens*`, `enx*`, `eth*`, `usb*`)

#### Scenario: Non-NetworkManager cloud hypervisors remain safe and undisturbed
- **WHEN** `roles/incus_server` runs on a hypervisor without active NetworkManager (such as `de-fsn1-hv-01`, managed by `ifupdown` + `50-cloud-init`)
- **THEN** NetworkManager is NOT force-installed or enabled on `eth0`, and the host's `ifupdown` configuration is audited for auto-reconnect/DHCP resilience separately

### Requirement: Network and USB network devices are protected from aggressive power management
Managed hypervisors SHALL prevent `powertop` or runtime-PM tuning from suspending physical Ethernet or USB network devices.

#### Scenario: powertop cannot put physical NICs or USB rescue adapters to sleep
- **WHEN** `roles/incus_server` runs on managed hypervisors
- **THEN** `powertop.service` is stopped and disabled everywhere (removed from `ansible/playbooks/hypervisor.yml`), and on bare-metal hosts (`virtualization_role != 'guest'`) persistent udev rules keep PCIe Ethernet controllers and USB network devices at `power/control=on` (and are removed on virtualized guests such as `de-fsn1-hv-01`)

### Requirement: Role-owned verification and live fault-injection confirm resilience
All Ansible tasks, templates, handlers, and read-only `tasks/verify.yml` assertions SHALL live inside their owning roles (`roles/incus_server/`, plus guard assertions in `roles/ovn_ic/` and `roles/wireguard_underlay/`), and recovery SHALL be proven via live fault-injection before archiving.

#### Scenario: Automated read-only verification guards against regression
- **WHEN** `hypervisor.yml`, `wireguard_underlay.yml`, or `ovn_ic.yml` runs with `--tags verify` (not check mode)
- **THEN** `roles/incus_server/tasks/verify.yml` confirms `powertop` disabled, bare-metal udev/runtime-PM protection, zero `NetworkManager --print-config` warnings for the OOB drop-in, physical/USB Ethernet not unmanaged, primary uplink default-route metric (`ip -j route show default dev <iface>`), and default IPv4 route on a declared primary uplink, while `roles/ovn_ic` and `roles/wireguard_underlay` confirm their NM drop-ins do not match `enp*`/`eno*`/`ens*`/`enx*`/`eth*`/`usb*`

#### Scenario: Live fault-injection passes before merging
- **WHEN** fixes are applied to `co-axm1-hv-01`
- **THEN** cable/USB unplug recovery, USB-Ethernet or phone-tethering hotplug DHCP acquisition without hijacking `enp4s0`'s default route, a `GL-MT6000` router reboot, and a full `co-axm1-hv-01` reboot all complete with `co-axm1-hv-01` automatically reconnecting and all `18/18` Ansible hosts returning green
