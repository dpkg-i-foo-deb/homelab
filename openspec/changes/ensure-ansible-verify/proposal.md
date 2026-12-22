# Proposal

## Why

A green Ansible run (`changed=0`) only proves configuration files and packages were written, not that the `wg-ovn` tunnel passes full `1420`-byte packets without fragmentation or that `IC-NB`/`IC-SB` bind exclusively to `10.250.0.1` and register both Availability Zones. Adding structured post-apply verification tasks (tagged `verify`, native modules first, strict `ansible.builtin.command` fallback) makes both `wireguard_underlay` and `ovn_ic` self-verifying without slowing down routine runs or failing in `--check` mode.

## What Changes

- Add `tasks/verify.yml` to `dpkg_i_foo_deb.homelab.wireguard_underlay` (imported from `tasks/main.yml` with `tags: [verify]`, runs automatically on every apply, skippable via `--skip-tags verify`, skipped in `--check` mode) validating:
  - `wg-quick@wg-ovn` service is active and enabled via `ansible.builtin.service_facts` (native module).
  - `/etc/wireguard/wg-ovn.conf` exists with owner `root:root` and mode `0600` via `ansible.builtin.stat` (native module).
  - `net.ipv4.conf.wg-ovn.rp_filter == 2` (and `net.ipv4.ip_forward == 1` on hub) via `ansible.builtin.slurp` on `/proc/sys/...` (native module).
  - Interface `wg-ovn` MTU (`1420`), expected IP, live handshake (within threshold), and full-size unfragmented spoke-to-hub ping (`ping -M do -s 1392 -c 3`) using `ansible.builtin.command` with `argv:`, `changed_when: false`, and `check_mode: false`.
- Add `tasks/verify.yml` to `dpkg_i_foo_deb.homelab.ovn_ic` (imported from `tasks/main.yml` with `tags: [verify]`, skipped in `--check` mode) **plus** a cross-host `post_tasks:` verification block in `ansible/playbooks/ovn_ic.yml` validating:
  - Local services (`openvswitch-switch`, `ovn-central`, `ovn-host`, `ovn-ic`, and `ovn-ic-db` on `ovn_ic_db`) are running and enabled via `ansible.builtin.service_facts` (native module).
  - Global `IC-NB` (`6645/tcp`) and `IC-SB` (`6646/tcp`) are reachable strictly on `10.250.0.1` via `ansible.builtin.wait_for` (native module) and NOT bound to `0.0.0.0` or `46.224.174.85` (via `ansible.builtin.command` running `ss -tlnH` with `argv:`, `changed_when: false`).
  - OVS `external_ids` (`ovn-encap-type=geneve`, `ovn-encap-ip`, `ovn-encap-csum=true`, `ovn-is-interconn=true`, `system-id`) and local `NB_Global` (`name`, `ic-route-adv=true`, `ic-route-learn=true`) match desired state via `ansible.builtin.command` (`argv:`, `changed_when: false`).
  - Cross-host `post_tasks:` check (`run_once: true`, `tags: [verify]`) runs `ovn-ic-sbctl --db=tcp:10.250.0.1:6646 show` after **all** hosts converge to assert both `co-axm1` and `de-fsn1` AZs and their gateway chassis appear.
- Add an **Ansible Verification Convention** rule to `AGENTS.md` (and update `roles/{wireguard_underlay,ovn_ic}/README.md` with `--tags verify` usage) so future roles follow the same native-first, strict `ansible.builtin.command` standard.

## Capabilities

### New Capabilities
- `ansible-verification`: Repository-wide standard for post-apply role verification tasks (`tasks/verify.yml`, `tags: [verify]`, default-on with `--skip-tags verify` bypass, `when: not ansible_check_mode`, native Ansible modules preferred, strict `ansible.builtin.command` fallback using `argv:` and `changed_when: false`, and cross-host checks in `post_tasks:`).

### Modified Capabilities
<!-- None — adds verification behavior without changing existing wireguard-underlay functional requirements. -->

## Impact

- **Roles**: `ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/wireguard_underlay/{tasks/verify.yml,tasks/main.yml,README.md}` and `ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/ovn_ic/{tasks/verify.yml,tasks/main.yml,README.md}`.
- **Playbooks**: `ansible/playbooks/ovn_ic.yml` (adds `post_tasks:` cross-host `ovn-ic-sbctl show` check tagged `verify`) and `ansible/playbooks/wireguard_underlay.yml` (optional `post_tasks:`? Kept inside role `verify.yml` unless cross-host needed — decided in `design.md`).
- **Agent docs**: `AGENTS.md` (adds concise Verification Task Convention section).
- **Zero runtime risk**: Read-only checks only; never modifies services, configs, ports, or firewalls.
