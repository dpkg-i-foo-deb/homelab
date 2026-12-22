# Tasks

## 1. Inventory and Variable Structure

- [x] 1.1 Add the `wireguard_underlay` group containing `hetzner-hypervisor` and `cube-hypervisor` to `ansible/inventory/production/hosts.yaml` and verify inventory parsing with `ansible-inventory --graph wireguard_underlay`.
- [x] 1.2 Create `ansible/inventory/production/group_vars/wireguard_underlay.yml` defining `wg_interface: wg-ovn` (role default remains `wg0`), `wg_port: 51830`, `wg_subnet: 10.250.0.0/24`, `wg_mtu: 1420`, `wg_keepalive: 25`, and `wg_hub_host: hetzner-hypervisor`; verify values load cleanly via `ansible-inventory --host cube-hypervisor`.
- [x] 1.3 Create `ansible/inventory/production/host_vars/hetzner-hypervisor/vars.yml` (`wg_role: hub`, `wg_address: 10.250.0.1/24`, `wg_endpoint: 46.224.174.85:51830`, placeholder comment for `wg_public_key`) and `ansible/inventory/production/host_vars/cube-hypervisor/vars.yml` (`wg_role: spoke`, `wg_address: 10.250.0.2/24`, placeholder comment for `wg_public_key`), ensuring zero plaintext secrets; verify with `ansible-inventory --host` for both hosts.
- [x] 1.4 Document the `ansible-vault create` schema for `host_vars/<host>/vault.yml` (`vault_wg_private_key`, optional `vault_wg_preshared_keys`) and future spoke onboarding steps in `ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/wireguard_underlay/README.md` (created in group 2) and verify no plaintext private keys exist in `git diff`.

## 2. WireGuard Underlay Ansible Role

- [x] 2.1 Scaffold `ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/wireguard_underlay/` with `defaults/main.yml`, `tasks/main.yml`, `templates/wg.conf.j2`, `handlers/main.yml`, `meta/main.yml`, and `README.md`, and verify the role directory structure matches existing roles in the collection.
- [x] 2.2 Implement pre-flight assertions in `tasks/main.yml` checking required variables (`wg_role`, `wg_address`, `vault_wg_private_key`, and every peer's `wg_public_key`), `wg_port not in [51820, 51821, 51822, 51823]` safety check, and `AllowedIPs` does not contain `0.0.0.0/0`; verify with `ansible-lint` that tasks follow `profile: production` (`strict: true`).
- [x] 2.3 Add package installation (`wireguard-tools`), `/etc/wireguard` directory permission hardening (`root:root`, `0700`), and `/etc/sysctl.d/90-wireguard-underlay.conf` tasks (`net.ipv4.ip_forward = 1` on hub; loose `rp_filter = 2` on `all`, `default`, and `{{ wg_interface }}` without duplicating `99-network-tuning.conf`), and verify with `ansible-lint`.
- [x] 2.4 Author `templates/wg.conf.j2` (`SaveConfig = false`, `MTU = {{ wg_mtu }}`, `ListenPort = {{ wg_port }}` on hub, spoke-to-hub `AllowedIPs = {{ wg_subnet }}` with `PersistentKeepalive = {{ wg_keepalive }}`, hub-to-spoke `AllowedIPs = <spoke_ip>/32`, optional `PresharedKey` when defined in `vault_wg_preshared_keys`) rendered with `owner: root`, `group: root`, `mode: '0600'`, and `no_log: true`; verify template rendering offline with `ansible-playbook --syntax-check` and a mock-vars test or `--check`.
- [x] 2.5 Implement handler(s) in `handlers/main.yml` to run live `wg syncconf` when `{{ wg_interface }}` is already active (avoiding tunnel drops when onboarding future spokes) and enable/start `wg-quick@{{ wg_interface }}` on boot; verify handler logic passes `ansible-lint`.

## 3. Standalone Playbook and Static Validation

- [x] 3.1 Create `ansible/playbooks/wireguard_underlay.yml` targeting `wireguard_underlay` and importing `dpkg_i_foo_deb.homelab.wireguard_underlay` (without modifying `ansible/playbooks/site.yml` or `.woodpecker/`); verify with `ansible-playbook --syntax-check ansible/playbooks/wireguard_underlay.yml`.
- [x] 3.2 Run `ansible-lint ansible/playbooks/wireguard_underlay.yml ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/wireguard_underlay/` and confirm zero warnings or errors under `.ansible-lint` strict production rules.

## 4. Secret Provisioning and Live Deployment Verification (User-Operated)

- [ ] 4.1 User generates WireGuard keypairs (and optional PSKs), populates `wg_public_key` in both `host_vars/<host>/vars.yml` files, and encrypts `vault_wg_private_key` (and optional `vault_wg_preshared_keys`) into `host_vars/<host>/vault.yml` via `ansible-vault`; verify `ansible-vault view` succeeds locally and `git status` shows only encrypted `$ANSIBLE_VAULT` files.
- [ ] 4.2 Open `51830/udp` inbound manually in the Hetzner Cloud Firewall for `hetzner-hypervisor` (no local host firewall is in use on either node), and confirm `6081/udp` and `6645-6646/tcp` remain closed on the Hetzner Cloud Firewall.
- [ ] 4.3 Run `ansible-playbook --check --diff ansible/playbooks/wireguard_underlay.yml --ask-vault-pass` and verify no unexpected changes touch existing bridges, `vpn-gateway`, or default routes.
- [ ] 4.4 Apply `ansible/playbooks/wireguard_underlay.yml` to `hetzner-hypervisor` and `cube-hypervisor`, then verify: (a) `wg show wg-ovn` reports a recent handshake on both hosts, (b) `ping -c 3 10.250.0.1` and `ping -c 3 10.250.0.2` succeed, (c) `ping -M do -s 1392 10.250.0.1` succeeds without fragmentation, and (d) existing `vpn-gateway` (`51820-51823/udp`), SSH, and Incus API access remain healthy.

## Workflow follow-up

- Archive the `add-wireguard-underlay` change once live deployment verification passes (`openspec archive add-wireguard-underlay`) so `openspec/specs/wireguard-underlay/spec.md` becomes the living baseline.
- Draft the next OpenSpec change (`deploy-ovn-ic`) targeting `10.250.0.1` / `10.250.0.2` as `ovn-encap-ip` with OVN logical network MTU `1360`.
