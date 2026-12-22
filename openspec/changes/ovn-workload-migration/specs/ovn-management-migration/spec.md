# Spec Delta

## Purpose

Replaces the legacy `management` Linux bridges (`10.0.1.0/24` on `co-axm1`, `10.0.251.0/24` on `de-fsn1`) directly with peered `type = "ovn"` networks using the same subnets and container IPs, preserving out-of-band hypervisor access, legacy cross-site routing via `transit`, and full hypervisor reboot recovery.

## ADDED Requirements

### Requirement: Out-of-band Incus API before bridge cutover
`cube-server` OpenTofu provider configuration SHALL target the hypervisor's out-of-band LAN IP (`https://192.168.8.10:8443`) rather than the virtual `management` gateway IP (`10.0.1.1:8443`) before the legacy `management` bridge is removed.

#### Scenario: API remains reachable after bridge removal
- **WHEN** the legacy `management` Linux bridge is destroyed on `co-axm1-hv-01`
- **THEN** OpenTofu and Incus CLI continue reaching `co-axm1-hv-01` over `https://192.168.8.10:8443` with no dependency on the overlay network

### Requirement: Recycled MTU-safe OVN management network
Both sites SHALL replace their legacy `management` bridge with a `type = "ovn"` network named `management` backed by `ovn-uplink`, recycling `10.0.1.1/24` (with `dns.nameservers = "10.0.2.5"`) on `co-axm1` and `10.0.251.1/24` on `de-fsn1`, with `ipv4.nat = true` and `bridge.mtu = "1360"`, remotely peered via `ovn-ic`.

#### Scenario: Matched peering generates shared management transit switch
- **WHEN** `management` (`type = "ovn"`) and its `ovn-ic-peer` remote peer are created on both sites
- **THEN** OVN-IC creates `ts-incus-ovn-ic-default-management` and each site learns the remote `10.0.1.0/24` or `10.0.251.0/24` route automatically

#### Scenario: Existing management IPs, ACLs, and inventory stay unchanged
- **WHEN** `de-fsn1-mon` (`10.0.251.11`), `de-fsn1-remote` (`10.0.251.10`), `co-axm1-ci` (`10.0.1.11`), and `co-axm1-bastion` (`10.0.1.10`) reattach to the new OVN `management` network
- **THEN** they retain their existing IP addresses with MTU `1360`, and `hosts.yaml`, `management-ingress-acl`, `termix.caddy.j2`, and `woodpecker.caddy.j2` require no IP changes

### Requirement: Pre-cutover fabric and egress NAT gates
Before deleting either legacy `management` bridge, operators SHALL confirm `ovn_ic.yml --tags verify` passes and verify `ovn-uplink` outbound NAT covers non-NATed `ipv4.routes` subnets using `ovn-smoke`.

#### Scenario: Fabric health gate prevents stale chassis bindings
- **WHEN** `ansible-playbook ansible/playbooks/ovn_ic.yml --tags verify` runs before cutover
- **THEN** both hypervisors confirm `/etc/openvswitch/system-id.conf` matches `external_ids:system-id`, owns `Encap(geneve, <wg-ip>)`, and reports zero `OVNSB commit failed` errors

#### Scenario: Outbound NAT confirmed prior to bridge removal
- **WHEN** outbound HTTPS/APT is tested from `ovn-smoke` (`ipv4.nat = false`) prior to cutover
- **THEN** traffic succeeds via `ovn-uplink`, proving recycled `10.0.1.0/24` and `10.0.251.0/24` will keep internet access after moving to `ovn-uplink`

### Requirement: Decoupled legacy cross-site routing via transit
Both `vpn-gateway` containers SHALL have their `eth3` (`management`) NIC removed, and unmigrated legacy cross-site subnets SHALL route via hypervisor host routes pointing to each site's `vpn-gateway` `transit` interface (`10.0.6.20` on `co-axm1`, `10.0.252.20` on `de-fsn1`).

#### Scenario: Management containers keep reaching unmigrated legacy subnets
- **WHEN** a container on OVN `management` connects to an unmigrated remote legacy subnet (such as `10.0.253.10` or `10.0.0.14`) or receives traffic from `wg_mgmt`/`wg_admin`
- **THEN** traffic routes through the hypervisor and `vpn-gateway`'s `transit` interface without needing `eth3` on `management`

### Requirement: OVN-compatible NIC security flags
When reattaching containers to OVN `management`, `nic_bridged`-only `security.port_isolation` and per-NIC `ipv6.address = "none"` SHALL be removed (IPv6 stays disabled on the `management` network itself), while `security.mac_filtering`, `security.ipv4_filtering`, and `security.ipv6_filtering` remain enforced; container-to-container OVN ACL isolation is deferred to a separate change.

#### Scenario: Incompatible bridge-only NIC flags removed cleanly
- **WHEN** `monitoring.tofu`, `remote.tofu`, `automation.tofu`, and `bastion.tofu` are applied against OVN `management`
- **THEN** `security.port_isolation` and per-NIC `ipv6.address = "none"` are absent and OVN port security enforces MAC/IP anti-spoofing

### Requirement: Staged hypervisor reboot recovery verification
After cutover completes on both sites, each hypervisor SHALL be rebooted one at a time to verify fully automatic startup ordering and dataplane recovery.

#### Scenario: Hypervisor reboot restores OVN-IC and management containers
- **WHEN** a hypervisor completes a full reboot
- **THEN** `wg-quick@wg-ovn.service` starts before `ovn-ic`, `ovn-controller` (and `ovn-ic-db` on `de-fsn1-hv-01`), both `--tags verify` playbooks pass, all `management` containers autostart with their original IPs and MTU `1360`, and cross-site `10.0.1.x ↔ 10.0.251.x` (`ping -M do -s 1332`) plus `ansible all -m ping` succeed without manual intervention
