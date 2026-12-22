# Tasks

## 1. Codebase Definitions (OpenTofu)

- [x] 1.1 Update `infra/environments/cube-server/providers.tofu` remote address from `https://10.0.1.1:8443` to `https://192.168.8.10:8443`; verify no other `.tofu` file hardcodes `10.0.1.1:8443`.
- [x] 1.2 Update `infra/environments/cube-server/networks/ovn-uplink.tofu` (`ipv4.routes = "10.242.1.0/24,10.0.1.0/24"`) and `infra/environments/vps-hetzner/networks/ovn-uplink.tofu` (`ipv4.routes = "10.242.2.0/24,10.0.251.0/24"`).
- [x] 1.3 Update `infra/environments/cube-server/networks/management.tofu` (`type = "ovn"`, `network = "ovn-uplink"`, `ipv4.address = "10.0.1.1/24"`, `ipv4.nat = true`, `bridge.mtu = "1360"`, `dns.nameservers = "10.0.2.5"`, `ipv6.address = "none"`), `infra/environments/vps-hetzner/networks/management.tofu` (`type = "ovn"`, `network = "ovn-uplink"`, `ipv4.address = "10.0.251.1/24"`, `ipv4.nat = true`, `bridge.mtu = "1360"`, `ipv6.address = "none"`), and `ovn_smoke` (`ipv4.nat = true`) in both `ovn.tofu` files, adding `incus_network_peer.management_remote` (`name = "ovn-ic-peer"`, `type = "remote"`, `target_integration = incus_network_integration.ovn_ic.name`) to both `ovn.tofu` files (keeping `incus_server.ovn` omitted).
- [x] 1.4 Remove `eth3` (`management`) from `infra/environments/vps-hetzner/default/system-containers/vpn-gateway.tofu` and `infra/environments/cube-server/system-containers/vpn-gateway.tofu`, and remove `security.port_isolation` from `vps-hetzner/default/system-containers/monitoring.tofu` and `remote.tofu` (keeping `mac`/`ipv4`/`ipv6_filtering`); validate both environments with `tofu fmt -check` and `tofu validate` (via scratch copy with provider `1.2.1`).

## 2. Pre-Cutover Safety Gates (User-Operated)

- [x] 2.1 Run `ansible-playbook ansible/playbooks/ovn_ic.yml --tags verify --ask-vault-pass` and `ansible-playbook ansible/playbooks/wireguard_underlay.yml --tags verify --ask-vault-pass`; confirm zero `OVNSB commit failed` errors and `/etc/openvswitch/system-id.conf` owns `Encap(geneve, <wg-ip>)`.
- [x] 2.2 Confirm `ovn-smoke` outbound HTTPS/APT works on both sites with `ipv4.nat = true` (`ovn-test-co` and `ovn-test-de` both verified `HTTP/2 200`; `ovn-test-co` verified un-NATed cross-site `10.242.1.2 > 10.242.2.2`).
- [x] 2.3 On `co-axm1-hv-01`, confirm `incus config get core.https_address` listens on `192.168.8.10:8443` (`0.0.0.0:8443` verified) and verify `tofu plan` reaches `https://192.168.8.10:8443` (`HTTP/2 200` from bastion confirmed).
- [x] 2.4 Inspect `ip route`, `wg show`, and firewall rules on both `vpn-gateway` containers to verify nothing breaks when `eth3` is removed (neither firewall references `eth3`; both hypervisors use `/etc/network/interfaces`; note persistent `transit` host routes remain optional if cross-site legacy reachability is needed during coexistence).

## 3. Direct Cutover — `de-fsn1` First, Then `co-axm1`

- [x] 3.1 Cut over `de-fsn1` `management` (`10.0.251.0/24`) with **zero `tofu destroy`**: detach `monitoring`/`remote` `eth0` and `vpn-gateway` `eth3`, delete empty legacy `management` bridge via `incus network delete management`, run `tofu state rm module.networks.incus_network.management`, run `tofu plan` confirming `0 to destroy`, then `tofu apply` (`ovn_uplink`, `management`, `management_remote`, `monitoring`, `remote` — reattaching `eth0` in-place without `security.port_isolation`), and start both containers.
- [x] 3.2 Verify `de-fsn1`: `ovn-ic-nbctl --db=tcp:10.250.0.1:6645 show` lists `ts-incus-ovn-ic-default-management`, `monitoring` and `remote` hold `10.0.251.11` / `10.0.251.10` with MTU `1360`, outbound HTTPS works, `ansible 'de-fsn1-remote:de-fsn1-mon:co-axm1-ci:co-axm1-bastion' -m ping` passes (note: legacy `de-fsn1-proxy` → `10.0.251.10:8080` deferred until `reverse-proxy` migrates onto OVN and peers locally).
- [x] 3.3 Cut over `co-axm1` `management` (`10.0.1.0/24`) with direct `192.168.8.10` SSH open and **zero `tofu destroy`**: detach `automation`/`bastion` `eth0` and `vpn-gateway` `eth3`, delete empty legacy `management` bridge, recreate OVN `management` + `ovn-ic-peer`, reattach `automation` (`10.0.1.11`) and `bastion` (`10.0.1.10`), reconcile OpenTofu state, and restart both containers (`mtu 1360`, `HTTP/2 200`, `ping -M do -s 1332` `0%` loss to both `10.0.251.10` and `10.0.251.11`).
- [x] 3.4 Verify `co-axm1` and cross-site: `tofu plan` on `co-axm1-bastion` (using `https://192.168.8.10:8443`) prints `No changes. Your infrastructure matches the configuration.` across all 5 migrated resources (`ovn_uplink`, `management`, `management_remote`, `automation`, `bastion`), after removing per-NIC `ipv6.address = "none"` from `automation.tofu` and `bastion.tofu`; cross-site `ping -c 4 -M do -s 1332` (`0%` loss) and Ansible ping across all 4 management containers pass.

## 4. Staged Hypervisor Reboot Recovery Validation

- [ ] 4.1 Reboot `de-fsn1-hv-01` (out-of-band SSH ready), then confirm `wg-quick@wg-ovn.service`, `ovn-ic-db`, `ovn-ic`, and `ovn-controller` start in order with zero new `OVNSB commit failed` errors, both `--tags verify` playbooks pass, `monitoring` and `remote` autostart on `management` with MTU `1360`, persisted `transit` routes exist, and cross-site ping to `10.0.1.10` succeeds. *(Partial: reboot completed and `monitoring`/`remote` autostarted at MTU `1360`; `grep -c` returned `7218623` historical lines — confirm `tail -n 20`, run both `--tags verify` playbooks, and ping in next session; see `HANDOFF.md`.)*
- [ ] 4.2 Reboot `co-axm1-hv-01` (direct `192.168.8.10` SSH ready), then confirm `wg-quick@wg-ovn.service`, `ovn-ic`, and `ovn-controller` start in order with zero `OVNSB commit failed` errors, both `--tags verify` playbooks pass, `automation` and `bastion` autostart on `management` with MTU `1360`, persisted `transit` routes exist, and `ansible all -m ping` + cross-site `ping -M do -s 1332` pass without manual intervention. *(Blocked on Blocker 1 decision and `4.1` completion; see `HANDOFF.md`.)*

## Workflow follow-up

- See [HANDOFF.md](HANDOFF.md) to resume this change from a session outside `code-server` (resolve `192.168.8.0/24` GL.iNet LAN → `10.0.1.10` and legacy `reverse-proxy` → `management` reachability without changing `cube`'s `enp4s0` into `br0`).

- Archive `ovn-workload-migration` once both sites and both hypervisor reboot checks pass.
- Propose a follow-up OpenSpec change for distributed OVN Network ACLs (replacing the removed `security.port_isolation` flags with stateful micro-segmentation across `co-axm1` and `de-fsn1`).
- Plan subsequent workload network migrations (`trusted`, `dmz`, `monitoring`, etc.) and clean up disposable `ovn-test-co` / `ovn-test-de` containers when no longer needed.
