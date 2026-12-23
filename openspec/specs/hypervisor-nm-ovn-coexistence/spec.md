# hypervisor-nm-ovn-coexistence Specification

## Purpose

Audits live NetworkManager and host network-stack configurations on both hypervisors, retires obsolete rules created for former Linux bridges, and enforces declarative, composable, role-owned unmanaged-device policies (`roles/wireguard_underlay` and `roles/ovn_ic`) so NetworkManager never interferes with OVN, OVS, Geneve, Incus uplinks, container virtual interfaces, or `wg-ovn`.

## Requirements

### Requirement: Audit live NetworkManager and competing network daemons before modification
Before writing or deleting any NetworkManager configuration, operators SHALL read (`cat`) all existing NetworkManager files and confirm which daemon owns each physical out-of-band interface on both hypervisors.

#### Scenario: Legacy bridge rules and daemon ownership are inspected on both hypervisors
- **WHEN** Phase 0 runs on `co-axm1-hv-01` and `de-fsn1-hv-01`
- **THEN** `/etc/NetworkManager/NetworkManager.conf`, `/etc/NetworkManager/conf.d/*`, `/usr/lib/NetworkManager/conf.d/*`, `/etc/NetworkManager/system-connections/*`, `/etc/NetworkManager/dispatcher.d/*`, `nmcli device status`, `ifupdown`/`systemd-networkd` configs, and `network-manager-ovs` package status are inspected in full

#### Scenario: Hosts without NetworkManager are left without unnecessary NM configs
- **WHEN** a hypervisor does not have NetworkManager installed or active (such as `de-fsn1-hv-01`, managed by `ifupdown` + `50-cloud-init`)
- **THEN** `wireguard_underlay` and `ovn_ic` skip deploying `/etc/NetworkManager/conf.d/` drop-ins on that host

### Requirement: Retire obsolete Linux-bridge NetworkManager rules and profiles
Obsolete unmanaged-device drop-ins created solely for retired legacy Linux bridges shall be removed once replaced by the declarative role-owned OVN coexistence policy.

#### Scenario: Former bridge rules are cleanly replaced
- **WHEN** `ovn_ic` runs on a hypervisor running NetworkManager (`co-axm1-hv-01`)
- **THEN** obsolete manual drop-in `/etc/NetworkManager/conf.d/99-incus-ignore.conf` is removed and replaced by declarative Ansible-managed drop-ins without leaving conflicting untracked files in `/etc/NetworkManager/conf.d/`

### Requirement: Declarative composable role-owned unmanaged-device policies protect OVN and wg-ovn
Every hypervisor running NetworkManager SHALL deploy separate, composable drop-ins owned by their respective roles — using named `[device-*]` sections with `managed=0` (avoiding `[keyfile] unmanaged-devices=` overwrite collisions) — and SHALL release externally-assumed matching devices at runtime without dropping kernel state.

#### Scenario: Role-owned drop-ins keep OVN, OVS, Geneve, Incus, and WireGuard unmanaged
- **WHEN** `wireguard_underlay.yml` and `ovn_ic.yml` run on `co-axm1-hv-01`
- **THEN** `roles/wireguard_underlay` manages `/etc/NetworkManager/conf.d/90-wireguard-unmanaged.conf` (`[device-wireguard-wg-quick]`) before starting `wg-quick@wg-ovn`, `roles/ovn_ic` manages `/etc/NetworkManager/conf.d/90-incus-ovn-unmanaged.conf` (`[device-incus-ovn-bridges]`, `[device-incus-ovn-tunnels-ports]`), both reload safely via `nmcli general reload conf` and release externally-assumed `wg-ovn`/`ovn-uplink` via `nmcli device set ... managed no`, and every protected interface reports `unmanaged` while `enp4s0` stays `connected`

#### Scenario: Read-only verification detects future NetworkManager drift
- **WHEN** `wireguard_underlay.yml` or `ovn_ic.yml` runs verification (`--tags verify`, not check mode) on a hypervisor running NetworkManager
- **THEN** read-only tasks (`argv:`, `changed_when: false`, `check_mode: false`) assert that each role's drop-in exists (`root:root`, `0644`), obsolete `99-incus-ignore.conf` is absent, and zero protected OVS/OVN/Geneve/`incusovn*`/`ovn-uplink`/`veth*`/`tap*`/`wg-ovn` interfaces are managed by NetworkManager
