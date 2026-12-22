# Tasks

## 1. Inventory Groups and OVN-IC Variables

- [x] 1.1 Add `ovn_ic_az` (`co-axm1-hv-01`, `de-fsn1-hv-01`) and `ovn_ic_db` (`de-fsn1-hv-01`) groups to `ansible/inventory/production/hosts.yaml`; verify membership via `ansible-inventory --graph ovn_ic_az` and `ansible-inventory --graph ovn_ic_db`.
- [x] 1.2 Create `ansible/inventory/production/group_vars/ovn_ic_az.yml` defining `ovn_ic_db_host: de-fsn1-hv-01`, `ovn_ic_db_ip: 10.250.0.1`, `ovn_ic_nb_port: 6645`, `ovn_ic_sb_port: 6646`, `ovn_encap_type: geneve`, `ovn_encap_csum: true`, `ovn_remote: unix:/run/ovn/ovnsb_db.sock`, and `ovn_target_logical_mtu: 1360`, and add `ovn_az_name: co-axm1` / `ovn_az_name: de-fsn1` to each hypervisor's `host_vars/<host>/vars.yml`; verify non-secret YAML syntax and variable values.

## 2. OVN-IC Ansible Role (`dpkg_i_foo_deb.homelab.ovn_ic`)

- [x] 2.1 Scaffold `ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/ovn_ic/` with `defaults/main.yml`, `tasks/main.yml`, `handlers/main.yml`, `templates/`, `meta/main.yml`, and `README.md` matching existing collection conventions; verify directory layout matches `roles/wireguard_underlay/`.
- [x] 2.2 Implement pre-flight assertions in `tasks/main.yml` validating `ovn_az_name`, `ovn_ic_db_ip` is private (`10.250.0.x`, never `0.0.0.0` or `46.224.174.85`), `ovn_ic_nb_port`/`ovn_ic_sb_port` do not collide with legacy ports (`51820-51823`, `51830`, `80`, `443`), and `wg-ovn` interface exists with the expected underlay IP; verify with `ansible-lint`.
- [x] 2.3 Add package installation tasks (`openvswitch-switch`, `ovn-host`, `ovn-central`, `ovn-ic` on `ovn_ic_az`, plus `ovn-ic-db` on `ovn_ic_db`) and systemd drop-in templates (`wait-wg-ovn.conf` setting `After=`/`Wants=wg-quick@wg-ovn.service`, `Restart=on-failure`, `RestartSec=5s`) plus `/etc/default/ovn-ic` pointing to `tcp:10.250.0.1:6645` / `6646` and local Unix sockets; verify templates and handlers pass `ansible-lint`.
- [x] 2.4 Add idempotent global IC-DB listener tasks (on `ovn_ic_db` only) configuring `ovn-ic-nbctl set-connection ptcp:6645:10.250.0.1` and `ovn-ic-sbctl set-connection ptcp:6646:10.250.0.1` (never `--db-ic-nb-create-insecure-remote=yes` / `0.0.0.0`), and verify `changed_when` idempotency under `ansible-lint` strict production profile.
- [x] 2.5 Add idempotent OVS `external_ids` tasks (`ovn-remote`, `ovn-encap-type=geneve`, `ovn-encap-ip`, `ovn-encap-csum=true`, `ovn-is-interconn=true`, `system-id={{ inventory_hostname }}`) and local `NB_Global` tasks (`name={{ ovn_az_name }}`, `options:ic-route-adv=true`, `options:ic-route-learn=true`) without touching Incus; document verification and rollback commands in `roles/ovn_ic/README.md`.

## 3. Standalone Playbook and Static Validation

- [x] 3.1 Create `ansible/playbooks/ovn_ic.yml` targeting `ovn_ic_az` and importing `dpkg_i_foo_deb.homelab.ovn_ic` (leaving `site.yml`, `.woodpecker/`, and `infra/environments/` untouched); verify with `ansible-playbook --syntax-check ansible/playbooks/ovn_ic.yml`.
- [x] 3.2 Run `ansible-lint ansible/playbooks/ovn_ic.yml ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/ovn_ic/` and confirm zero failures and zero warnings under `.ansible-lint` strict production rules.

## 4. Live Deployment & Verification (User-Operated)

- [x] 4.1 Confirm `wg-ovn` passes `ping -M do -s 1392 10.250.0.1` from `co-axm1-hv-01` and inspect the installed OS/systemd units (`ovn-ic`, `ovn-ic-db`, `ovn-ovsdb-server-ic-*`) on both hypervisors so unit drop-in names match the host OS.
- [x] 4.2 Run `ansible-playbook --check --diff ansible/playbooks/ovn_ic.yml --ask-vault-pass` and then apply `ansible/playbooks/ovn_ic.yml` to `de-fsn1-hv-01` and `co-axm1-hv-01`.
- [x] 4.3 Verify live state: (a) on `de-fsn1-hv-01`, `ss -tlnp | grep -E '664[1256]'` shows `6645`/`6646` bound ONLY to `10.250.0.1` (and `6641`/`6642` not on public IP), (b) `ovn-nbctl list NB_Global` shows `co-axm1` / `de-fsn1` with `ic-route-adv=true` and `ic-route-learn=true`, (c) `ovn-ic-sbctl show` shows both AZs and gateway chassis registered cleanly, and (d) Incus, existing bridges, `vpn-gateway` (`51820–51823/udp`), and `wg-ovn` (`51830/udp`) remain healthy.

## Workflow follow-up

- Archive `deploy-ovn-ic` once live verification passes (`openspec archive deploy-ovn-ic`) so `openspec/specs/ovn-ic-fabric/spec.md` becomes the living baseline.
- Draft the next OpenSpec change (`add-parallel-ovn-networks`) to connect Incus `network.ovn.northbound_connection`, create `incus_network_integration` + parallel `type = "ovn"` networks (MTU `1360`), and peer them with `incus_network_peer` (`type = "remote"`).
