# Spec Delta

## Purpose

Audits live NetworkManager and host network-stack configurations on both hypervisors, retires obsolete rules created for former Linux bridges, and enforces a declarative, composable, reboot-safe unmanaged-device policy so NetworkManager never interferes with OVN, OVS, Geneve, Incus uplinks, container virtual interfaces, or `wg-ovn`.

## ADDED Requirements

### Requirement: Audit live NetworkManager and competing network daemons before modification
Before writing or deleting any NetworkManager configuration, operators SHALL read (`cat`) all existing NetworkManager files and confirm which daemon owns each physical out-of-band interface on both hypervisors.

#### Scenario: Legacy bridge rules and daemon ownership are inspected on both hypervisors
- **WHEN** Phase 0 runs on `co-axm1-hv-01` and `de-fsn1-hv-01`
- **THEN** `/etc/NetworkManager/NetworkManager.conf`, `/etc/NetworkManager/conf.d/*`, `/usr/lib/NetworkManager/conf.d/*`, `/etc/NetworkManager/system-connections/*`, `/etc/NetworkManager/dispatcher.d/*`, `nmcli device status`, `systemd-networkd`/`ifupdown` configs, and `nm-openvswitch` package status are inspected in full

#### Scenario: Hosts without NetworkManager are left without unnecessary NM configs
- **WHEN** a hypervisor does not have NetworkManager installed or active (for example, managed solely by `ifupdown` or `systemd-networkd`)
- **THEN** Ansible skips deploying `/etc/NetworkManager/conf.d/90-incus-ovn-unmanaged.conf` on that host and records its actual owning network daemon instead

### Requirement: Retire obsolete Linux-bridge NetworkManager rules and profiles
Obsolete unmanaged-device drop-ins and connection profiles created solely for retired legacy Linux bridges or retired WireGuard tunnels SHALL be removed once replaced by the declarative OVN coexistence policy.

#### Scenario: Former bridge rules are cleanly replaced
- **WHEN** cleanup runs on a hypervisor running NetworkManager
- **THEN** obsolete manual drop-ins/profiles referencing retired bridges (`trusted`, `dns`, `monitoring`, `reverse_proxy`, `dmz`, `transit`, `torrent`, `untrusted`, `management`, `incusbr*`) or retired `wg_*` tunnels are removed, leaving zero conflicting untracked files in `/etc/NetworkManager/conf.d/`

### Requirement: Declarative composable unmanaged-device policy protects OVN and wg-ovn
Every hypervisor running NetworkManager SHALL deploy an Ansible-managed `/etc/NetworkManager/conf.d/90-incus-ovn-unmanaged.conf` using named `[device-*]` sections with `managed=0` (avoiding `[keyfile] unmanaged-devices=` overwrite collisions) so NetworkManager never manages OVS, OVN, Geneve, Incus uplinks, container virtual ports, or `wg-quick`-managed WireGuard interfaces.

#### Scenario: OVN, OVS, Geneve, Incus, and WireGuard devices stay unmanaged across reloads and reboots
- **WHEN** `/etc/NetworkManager/conf.d/90-incus-ovn-unmanaged.conf` is applied and reloaded with `nmcli general reload conf`
- **THEN** `br-int`, `ovs-system`, `ovn-uplink`, `incusovn*`, `genev_sys_*`, `veth*`, `tap*`, `ovn-*`, and `wg-ovn` (`type:wireguard`) all report `unmanaged` in `nmcli device status`, while physical out-of-band NICs (`enp4s0`, `eth0`) remain unaffected and connected

#### Scenario: Read-only verification detects future NetworkManager drift
- **WHEN** Ansible verification runs with `--tags verify` (and not check mode) on a hypervisor running NetworkManager
- **THEN** read-only tasks (`argv:`, `changed_when: false`, `check_mode: false`) assert that `/etc/NetworkManager/conf.d/90-incus-ovn-unmanaged.conf` exists with expected ownership/mode and that zero OVS/OVN/Geneve/`incusovn*`/`ovn-uplink`/`veth*`/`wg-ovn` interfaces are managed by NetworkManager
