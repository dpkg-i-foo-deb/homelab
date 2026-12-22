# Tasks

## 1. Parallel Uplink Bridges (`networks/` Modules)

- [x] 1.1 Create `infra/environments/cube-server/networks/ovn-uplink.tofu` defining `incus_network.ovn_uplink` (`name = "ovn-uplink"`, `type = "bridge"`, `ipv4.address = "10.240.0.1/24"`, `ipv4.nat = true`, `ipv4.dhcp = false`, `ipv4.ovn.ranges = "10.240.0.10-10.240.0.250"`, `ipv4.routes = "10.242.1.0/24"`, `ipv6.address = "none"`) and export `output "ovn_uplink"` in `infra/environments/cube-server/networks/outputs.tofu`; verify with `tofu -chdir=infra/environments/cube-server validate`.
- [x] 1.2 Create `infra/environments/vps-hetzner/networks/ovn-uplink.tofu` defining `incus_network.ovn_uplink` (`name = "ovn-uplink"`, `type = "bridge"`, `ipv4.address = "10.241.0.1/24"`, `ipv4.nat = true`, `ipv4.dhcp = false`, `ipv4.ovn.ranges = "10.241.0.10-10.241.0.250"`, `ipv4.routes = "10.242.2.0/24"`, `ipv6.address = "none"`) and export `output "ovn_uplink"` in `infra/environments/vps-hetzner/networks/outputs.tofu`; verify with `tofu -chdir=infra/environments/vps-hetzner validate`.

## 2. Incus OVN & OVN-IC Integration (`ovn.tofu`)

- [x] 2.1 Create `infra/environments/cube-server/ovn.tofu` declaring `incus_network_integration.ovn_ic` (`name = "ovn-ic"`, `type = "ovn"`, `tcp:10.250.0.1:6645` / `6646`), `incus_network.ovn_smoke` (`type = "ovn"`, `network = module.networks.ovn_uplink.name`, `ipv4.address = "10.242.1.1/24"`, `ipv4.nat = false`, `bridge.mtu = "1360"`, `ipv6.address = "none"`), and `incus_network_peer.ovn_smoke_remote` (`name = "ovn-ic-peer"`, `type = "remote"`, `target_integration = incus_network_integration.ovn_ic.name`); bump `lxc/incus` provider pins to `1.2.1`; omit `incus_server.ovn` (Incus defaults to `unix:/run/ovn/ovnnb_db.sock` and strips default keys); verify `tofu fmt -check` passes.
- [x] 2.2 Create `infra/environments/vps-hetzner/ovn.tofu` with matching `incus_network_integration.ovn_ic`, `incus_network.ovn_smoke` (`ipv4.address = "10.242.2.1/24"`, `ipv4.nat = false`, `bridge.mtu = "1360"`), and `incus_network_peer.ovn_smoke_remote` so both sites share `ts-incus-ovn-ic-default-ovn-smoke`; verify `tofu fmt -check` passes.

## 3. Local Validation and Safety Review

- [x] 3.1 Run `tofu -chdir=infra/environments/cube-server validate` and `tofu -chdir=infra/environments/vps-hetzner validate` (skipping `plan`/`apply` here because state lives on `co-axm1-bastion`) and confirm zero errors.
- [x] 3.2 Run `git status` and `git diff --stat` to confirm zero existing bridges, ACLs, running containers, or the unrelated dirty `reverse-proxy.tofu` file were modified.

## 4. Bastion Apply & End-to-End Smoke Verification (User-Operated)

- [x] 4.1 On `co-axm1-bastion`, apply `vps-hetzner` and targeted `cube-server` OVN resources with zero changes to existing production networks or containers (avoiding unrelated pre-existing drift on `cube-server`).
- [x] 4.2 Verify control-plane alignment: `ts-incus-ovn-ic-default-ovn-smoke` created automatically, `ovn-nbctl lr-route-list` shows learned remote `10.242.x.0/24` and `10.241.0.0/24` routes, and Geneve tunnel port `ovn-b4935e-0` (`10.250.0.2 -> 10.250.0.1`) established after fixing `roles/ovn_ic` to keep Debian's `/etc/openvswitch/system-id.conf` authoritative.
- [x] 4.3 Launch disposable containers (`ovn-test-co`, `ovn-test-de` on storage pool `virt-main` attached to `ovn-smoke`), verify DHCP lease (`10.242.1.2`), `eth0` MTU `1360`, cross-site ping (`0%` loss, `~186 ms`), and unfragmented `ping -c 4 -M do -s 1332 10.242.1.2` (`0%` loss, `~203 ms` avg RTT). (Delete both disposable containers if not already removed.)

## Workflow follow-up

- Archive `add-parallel-ovn-networks` once the disposable cross-site container smoke test passes (`openspec archive add-parallel-ovn-networks`).
- Draft the next OpenSpec change (`migrate-workloads`) when ready to create production `type = "ovn"` networks, ACLs, and migrate containers one at a time.
