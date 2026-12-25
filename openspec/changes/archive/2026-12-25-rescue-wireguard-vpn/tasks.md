# Tasks: Rescue WireGuard VPN (`wg-rescue`)

## 0. Pre-Flight Verification (Read-Only)

- [x] 0.1 `ON bmc@hetzner-vps` — confirm UDP `51820` is free (`sudo ss -lunp | grep 5182` returns nothing) and check whether a host firewall (`nft list tables`, `ufw status`) or Hetzner Cloud Firewall blocks UDP `51820`.
- [x] 0.2 Decide final name for the Android tablet peer (placeholder: `tab-admin-01`, IP `10.255.0.100/24`).

## 1. Ansible Role & Playbook Implementation

- [x] 1.1 Create `roles/wireguard_rescue` (`defaults/main.yml`, `handlers/main.yml`, `tasks/main.yml`, `tasks/verify.yml`, `templates/wg-rescue.conf.j2`, `templates/91-wireguard-rescue-unmanaged.conf.j2`) following native Ansible module conventions (no unnecessary `command`/`shell`; `no_log: true` on key templates; pre-flight asserts rejecting `0.0.0.0/0` and port collision with `wg-ovn` `51830`).
- [x] 1.2 Create `ansible/playbooks/wireguard_rescue.yml` targeting `wireguard_rescue`.
- [x] 1.3 Add `wireguard_rescue` group to `ansible/inventory/production/hosts.yaml` (`de-fsn1-hv-01`, `co-axm1-hv-01`) and create `ansible/inventory/production/group_vars/wireguard_rescue.yml` (`wg_rescue_interface`, `wg_rescue_port: 51820`, `wg_rescue_subnet: 10.255.0.0/24`, `wg_rescue_clients` list with tablet placeholder at `10.255.0.100/24`).
- [x] 1.4 Update `roles/wireguard_underlay/defaults/main.yml` and `tasks/verify.yml` to allow-list `wg-rescue` (`wg_allowed_extra_interfaces: ['wg-rescue']` in `inventory/production/group_vars/wireguard_underlay.yml`).
- [x] 1.5 Verify `51820` remains in `ovn_forbidden_ports` (`roles/ovn_ic/defaults/main.yml`).

## 2. Keys & Live Rollout (Operator Steps)

- [x] 2.1 Generate fresh WireGuard keypairs for `de-fsn1-hv-01` and `co-axm1-hv-01` (distinct from `wg-ovn`); store `wg_rescue_public_key` in `host_vars/<host>/vars.yml` and `vault_wg_rescue_private_key` in `host_vars/<host>/vault.yml` (encrypted with `ansible-vault`).
- [x] 2.2 Generate the Android tablet keypair inside the WireGuard Android app and add **only** its public key to `group_vars/wireguard_rescue.yml`.
- [ ] 2.3 Run `ansible-lint ansible/playbooks/` and `ansible-playbook --syntax-check ansible/playbooks/wireguard_rescue.yml`. *(Not installed in devbox; run via CI or on `bastion`.)*
- [x] 2.4 From `bastion`, run **targeted** playbooks (never full `site.yml`):
  - `ansible-playbook ansible/playbooks/wireguard_rescue.yml --ask-vault-pass --ask-become-pass`
  - `ansible-playbook ansible/playbooks/wireguard_underlay.yml --tags verify --ask-vault-pass --ask-become-pass`

## 3. Verification, Living Docs & Archive

- [x] 3.1 Verify `wg show wg-rescue` shows active handshakes from `co-axm1-hv-01` and the Android tablet, and verify direct SSH over `10.255.0.1` and `10.255.0.2` from the tablet (on cellular/off-LAN).
- [x] 3.2 Confirm `wg-ovn` and OVN-IC remain healthy (`wireguard_underlay.yml --tags verify` passes).
- [x] 3.3 Update `README.md` Mermaid diagram(s) and reference tables with `wg-rescue` (`10.255.0.0/24`, UDP `51820`), `de-fsn1-hv-01` (`10.255.0.1`), `co-axm1-hv-01` (`10.255.0.2`), and the tablet client peer (`10.255.0.100`).
- [x] 3.4 Mark *"Re-create the rescue WireGuard VPN properly"* done in `openspec/ROADMAP.md`, sync specs, and archive `rescue-wireguard-vpn`.
