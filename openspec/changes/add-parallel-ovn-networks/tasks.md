# Tasks

## 1. Parallel Uplink Bridges (`networks/` Modules)

- [x] 1.1 Create `infra/environments/cube-server/networks/ovn-uplink.tofu` defining `incus_network.ovn_uplink` (`name = "ovn-uplink"`, `type = "bridge"`, `ipv4.address = "10.240.0.1/24"`, `ipv4.nat = true`, `ipv4.ovn.ranges = "10.240.0.10-10.240.0.250"`, `ipv6.address = "none"`) and export `output "ovn_uplink"` in `infra/environments/cube-server/networks/outputs.tofu`; verify with `tofu -chdir=infra/environments/cube-server validate`.
- [x] 1.2 Create `infra/environments/vps-hetzner/networks/ovn-uplink.tofu` defining `incus_network.ovn_uplink` (`name = "ovn-uplink"`, `type = "bridge"`, `ipv4.address = "10.241.0.1/24"`, `ipv4.nat = true`, `ipv4.ovn.ranges = "10.241.0.10-10.241.0.250"`, `ipv6.address = "none"`) and export `output "ovn_uplink"` in `infra/environments/vps-hetzner/networks/outputs.tofu`; verify with `tofu -chdir=infra/environments/vps-hetzner validate`.

## 2. Incus OVN & OVN-IC Integration (`ovn.tofu`)

- [x] 2.1 Create `infra/environments/cube-server/ovn.tofu` declaring `incus_server.ovn` (`network.ovn.northbound_connection = "unix:/run/ovn/ovnnb_db.sock"`), `incus_network_integration.ovn_ic` (`name = "ovn-ic"`, `type = "ovn"`, `tcp:10.250.0.1:6645` / `6646`), `incus_network.ovn_smoke` (`type = "ovn"`, `network = module.networks.ovn_uplink.name`, `ipv4.address = "10.242.1.1/24"`, `bridge.mtu = "1360"`, `ipv6.address = "none"`, `depends_on = [incus_server.ovn]`), and `incus_network_peer.ovn_smoke_remote` (`type = "remote"`, `target_integration = incus_network_integration.ovn_ic.name`); verify `tofu fmt -check` passes.
- [x] 2.2 Create `infra/environments/vps-hetzner/ovn.tofu` with matching `incus_server.ovn`, `incus_network_integration.ovn_ic`, `incus_network.ovn_smoke` (`ipv4.address = "10.242.2.1/24"`, `bridge.mtu = "1360"`), and `incus_network_peer.ovn_smoke_remote` so both sites share `ts-incus-ovn-ic-default-ovn-smoke`; verify `tofu fmt -check` passes.

## 3. Local Validation and Safety Review

- [x] 3.1 Run `tofu -chdir=infra/environments/cube-server validate` and `tofu -chdir=infra/environments/vps-hetzner validate` (skipping `plan`/`apply` here because state lives on `co-axm1-bastion`) and confirm zero errors.
- [x] 3.2 Run `git status` and `git diff --stat` to confirm zero existing bridges, ACLs, running containers, or the unrelated dirty `reverse-proxy.tofu` file were modified.

## 4. Bastion Apply & End-to-End Smoke Verification (User-Operated)

- [ ] 4.1 On `co-axm1-bastion`, run `tofu plan` for both `vps-hetzner` and `cube-server` and confirm **zero** changes or destroys affect existing production networks or containers (only `ovn_uplink`, `incus_server.ovn`, `ovn_ic`, `ovn_smoke`, and `ovn_smoke_remote` are created), then apply both environments.
- [ ] 4.2 Verify control-plane alignment: (a) `ovn-ic-nbctl --db=tcp:10.250.0.1:6645 show` lists `ts-incus-ovn-ic-default-ovn-smoke`, (b) `incus network peer list ovn-smoke` shows active peering on both remotes, and (c) `ovn-nbctl lr-route-list` shows each site learned the remote `10.242.x.0/24` subnet automatically.
- [ ] 4.3 Launch two disposable test containers (one per site attached to `ovn-smoke`), verify DHCP lease, `ip link show eth0` shows MTU `1360`, cross-site ping succeeds, and `ping -M do -s 1332` passes without fragmentation (falling back to `sudo ethtool -K wg-ovn gro off` if drops occur under bulk TCP), then delete both disposable containers.

## Workflow follow-up

- Archive `add-parallel-ovn-networks` once the disposable cross-site container smoke test passes (`openspec archive add-parallel-ovn-networks`).
- Draft the next OpenSpec change (`migrate-workloads`) when ready to create production `type = "ovn"` networks, ACLs, and migrate containers one at a time.
