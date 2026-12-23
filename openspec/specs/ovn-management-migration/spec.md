# ovn-management-migration Specification

## Purpose

Replaces the legacy `management` Linux bridges (`10.0.1.0/24` on `co-axm1`, `10.0.251.0/24` on `de-fsn1`) directly with peered `type = "ovn"` networks using the same subnets and container IPs, preserving out-of-band hypervisor access, accepted pure-VPC isolation (Option B), and full hypervisor reboot recovery.

## Requirements

### Requirement: Out-of-band Incus API before bridge cutover
`cube-server` OpenTofu provider configuration SHALL target the hypervisor's out-of-band LAN IP (`https://192.168.8.10:8443`) rather than the virtual `management` gateway IP (`10.0.1.1:8443`) before the legacy `management` bridge is removed.

#### Scenario: API remains reachable after bridge removal
- **WHEN** the legacy `management` Linux bridge is destroyed on `co-axm1-hv-01`
- **THEN** OpenTofu and Incus CLI continue reaching `co-axm1-hv-01` over `https://192.168.8.10:8443` with no dependency on the overlay network

### Requirement: Recycled MTU-safe OVN management network
Both sites SHALL replace their legacy `management` bridge with a `type = "ovn"` network named `management` backed by `ovn-uplink`, recycling `10.0.1.1/24` (with `dns.nameservers = "10.0.2.5"`) on `co-axm1` and `10.0.251.1/24` on `de-fsn1`, with `ipv4.nat = true`, `ipv6.address = "none"`, and `bridge.mtu = "1360"`, remotely peered via `ovn-ic`.

#### Scenario: Matched peering generates shared management transit switch
- **WHEN** `management` (`type = "ovn"`) and its `ovn-ic-peer` remote peer are created on both sites
- **THEN** OVN-IC creates `ts-incus-ovn-ic-default-management` and each site learns the remote `10.0.1.0/24` or `10.0.251.0/24` route automatically

#### Scenario: Existing management IPs, ACLs, and inventory stay unchanged
- **WHEN** `de-fsn1-mon` (`10.0.251.11`), `de-fsn1-remote` (`10.0.251.10`), `co-axm1-ci` (`10.0.1.11`), and `co-axm1-bastion` (`10.0.1.10`) reattach to the new OVN `management` network
- **THEN** they retain their existing IP addresses with MTU `1360`, and `hosts.yaml`, `management-ingress-acl`, `termix.caddy.j2`, and `woodpecker.caddy.j2` require no IP changes

### Requirement: Pre-cutover fabric and egress NAT gates
Before deleting either legacy `management` bridge, operators SHALL confirm `ovn_ic.yml --tags verify` passes and verify outbound NAT works with `ipv4.nat = true` behind bridged `ovn-uplink` using `ovn-smoke`.

#### Scenario: Fabric health gate prevents stale chassis bindings
- **WHEN** `ansible-playbook ansible/playbooks/ovn_ic.yml --tags verify` runs before cutover
- **THEN** both hypervisors confirm `/etc/openvswitch/system-id.conf` matches `external_ids:system-id`, owns `Encap(geneve, <wg-ip>)`, and reports zero `OVNSB commit failed` errors

#### Scenario: Outbound NAT confirmed prior to bridge removal
- **WHEN** outbound HTTPS/APT is tested from `ovn-smoke` (`ipv4.nat = true`) prior to cutover
- **THEN** internet egress SNATs strictly to `outport == "incus-net*-lr-lrp-ext"` via `ovn-uplink` (`10.240.0.x` / `10.241.0.x`) while cross-site OVN-IC traffic keeps native source IPs, proving recycled `10.0.1.0/24` and `10.0.251.0/24` keep internet access

### Requirement: Pure-VPC network isolation and vpn-gateway decoupling
Both `vpn-gateway` containers SHALL have their `eth3` (`management`) NIC removed without flattening `cube-server`'s `enp4s0` into an unmanaged `br0`. Under the accepted Option B pure-VPC isolation model, legacy bridges and the `192.168.8.0/24` LAN remain intentionally isolated from direct inbound access to OVN `management` container IPs until consuming networks migrate onto OVN (with local peering) or explicit `incus_network_forward` entries are added.

#### Scenario: Management containers keep cross-site OVN-IC and local egress while staying isolated inbound
- **WHEN** `eth3` is removed from both `vpn-gateway` containers and no `transit` static routes are configured on hypervisors during coexistence
- **THEN** OVN `management` containers communicate natively cross-site over OVN-IC (`10.0.1.x ↔ 10.0.251.x`), reach the internet and local-site legacy bridges outbound via `ovn-uplink` NAT, and reject direct inbound access from `192.168.8.0/24` and unmigrated legacy bridges; unmigrated remote legacy containers remain accessible out-of-band via their hypervisor

### Requirement: OVN-compatible NIC security flags
When reattaching containers to OVN `management`, `nic_bridged`-only `security.port_isolation` and per-NIC `ipv6.address = "none"` SHALL be removed (IPv6 stays disabled on the `management` network itself), while `security.mac_filtering`, `security.ipv4_filtering`, and `security.ipv6_filtering` remain enforced; container-to-container OVN ACL isolation is deferred to a separate change.

#### Scenario: Incompatible bridge-only NIC flags removed cleanly
- **WHEN** `monitoring.tofu`, `remote.tofu`, `automation.tofu`, and `bastion.tofu` are applied against OVN `management`
- **THEN** `security.port_isolation` and per-NIC `ipv6.address = "none"` are absent and OVN port security enforces MAC/IP anti-spoofing

### Requirement: Staged hypervisor reboot recovery verification
After cutover completes on both sites, each hypervisor SHALL be rebooted one at a time to verify fully automatic startup ordering and dataplane recovery.

#### Scenario: Hypervisor reboot restores OVN-IC and management containers
- **WHEN** a hypervisor completes a full reboot
- **THEN** `wg-quick@wg-ovn.service`, `ovn-ic`, `ovn-controller` (and `ovn-ic-db` on `de-fsn1-hv-01`) start automatically with zero new `OVNSB commit failed` errors, both `--tags verify` playbooks pass, all `management` containers autostart with their original IPs and MTU `1360`, cross-site `10.0.1.x ↔ 10.0.251.x` (`ping -M do -s 1332`) passes with `0%` loss, and `ansible all -m ping` succeeds for all hypervisors, migrated OVN `management` hosts, and local-site `co-axm1` hosts (with unmigrated remote `de-fsn1` legacy-bridge hosts remaining isolated by design)
