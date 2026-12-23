# Proposal

## Why

With the encrypted `wg-ovn` WireGuard underlay (`10.250.0.0/24`, UDP `51830`) live and inventory identifiers standardized (`co-axm1-hv-01`, `de-fsn1-hv-01`), both hypervisors are ready for the multi-region SDN layer. Deploying independent local **OVS + OVN** control planes on each site linked via **OVN Interconnection (OVN-IC)** isolates failures per region, eliminates static inter-site routing, and prepares both Incus deployments without touching existing bridges or running containers yet.

## What Changes

- Add inventory groups `ovn_ic_az` (`co-axm1-hv-01`, `de-fsn1-hv-01`) and `ovn_ic_db` (`de-fsn1-hv-01`) in `ansible/inventory/production/hosts.yaml`, plus `ansible/inventory/production/group_vars/ovn_ic_az.yml` and per-host `ovn_az_name` (`co-axm1` / `de-fsn1`) in `host_vars/<host>/vars.yml`.
- Introduce a new Ansible role `dpkg_i_foo_deb.homelab.ovn_ic` under `ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/` that installs and configures `openvswitch-switch`, `ovn-host`, `ovn-central`, `ovn-ic`, and (on `ovn_ic_db` only) `ovn-ic-db`.
- Bind all inter-site OVN/OVN-IC traffic strictly to the `wg-ovn` underlay (`10.250.0.1` / `10.250.0.2`), keeping local `NB`/`SB` DBs on Unix sockets and global `IC-NB` (`6645/tcp`) / `IC-SB` (`6646/tcp`) bound strictly to `10.250.0.1` — never `0.0.0.0` or `46.224.174.85`.
- Configure each site as an independent Availability Zone (`NB_Global . name = co-axm1` / `de-fsn1`) with `options:ic-route-adv=true`, `options:ic-route-learn=true`, `ovn-encap-type=geneve`, `ovn-encap-csum=true`, and `ovn-is-interconn=true`.
- Add systemd ordering drop-ins so `ovn-ic` and `ovn-ic-db` wait for `wg-quick@wg-ovn.service` and automatically recover (`Restart=on-failure`) after reboots or transient link drops.
- Add a standalone playbook `ansible/playbooks/ovn_ic.yml` (leaving `site.yml`, `.woodpecker/`, Incus daemon settings, existing bridges, and OpenTofu files untouched).

## Capabilities

### New Capabilities
- `ovn-ic-fabric`: Independent per-site OVS/OVN control planes interconnected via OVN-IC over the encrypted `wg-ovn` underlay, with strict underlay-only socket binding, unique Availability Zone names, automatic route advertisement/learning, gateway chassis designation, and reboot-safe systemd ordering.

### Modified Capabilities
<!-- None — this change layers OVS/OVN/OVN-IC cleanly on top of the existing wireguard-underlay capability without modifying underlay requirements. -->

## Impact

- **Ansible inventory & vars**: `ansible/inventory/production/hosts.yaml` (`ovn_ic_az`, `ovn_ic_db` groups), `ansible/inventory/production/group_vars/ovn_ic_az.yml`, `ansible/inventory/production/host_vars/{co-axm1-hv-01,de-fsn1-hv-01}/vars.yml`.
- **Ansible role & playbook**: New role `ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/ovn_ic/` and standalone playbook `ansible/playbooks/ovn_ic.yml`.
- **Hypervisor hosts (when applied later)**: Packages `openvswitch-switch`, `ovn-host`, `ovn-central`, `ovn-ic`, and (on `de-fsn1-hv-01`) `ovn-ic-db`; OVS `external_ids`; local `NB_Global` options; systemd drop-ins for `wg-ovn` dependency; listeners on `10.250.0.1:6645/tcp`, `10.250.0.1:6646/tcp`, and `6081/udp` over `wg-ovn`.
- **Unchanged (zero blast radius)**: Incus daemon config, existing Incus bridges (`10.0.x.0/24` / `10.0.25x.0/24`), `vpn-gateway` (`51820–51823/udp`), `wg-ovn` (`51830/udp`), `infra/environments/`, `site.yml`, and `.woodpecker/`.
- **Unblocks follow-up change**: `add-parallel-ovn-networks` (wiring Incus `network.ovn.northbound_connection`, `incus_network_integration`, parallel `type = "ovn"` networks at MTU `1360`, and remote `incus_network_peer`).
