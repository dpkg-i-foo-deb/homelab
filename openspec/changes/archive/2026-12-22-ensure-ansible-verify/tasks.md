# Tasks

## 1. Repository Verification Standard

- [x] 1.1 Update `AGENTS.md` with a concise Ansible Verification Convention section specifying `tasks/verify.yml`, `tags: [verify]` (skippable via `--skip-tags verify`), `when: not ansible_check_mode`, native-module-first preference, `ansible.builtin.command` fallback rules (`argv:`, `changed_when: false`, `check_mode: false`), and `post_tasks:` for cross-host assertions; verify the section aligns with `openspec/changes/ensure-ansible-verify/specs/ansible-verification/spec.md`.

## 2. WireGuard Underlay Verification (`roles/wireguard_underlay`)

- [x] 2.1 Create `ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/wireguard_underlay/tasks/verify.yml` using native modules (`ansible.builtin.service_facts`, `ansible.builtin.stat`, `ansible.builtin.slurp`, `ansible.builtin.setup` network facts with hyphen-to-underscore normalization) plus strict `ansible.builtin.command` fallbacks (`wg show <iface> latest-handshakes` and spoke-to-hub `ping -M do -s <wg_mtu-28> -c 3 -W 5`); verify all commands use `argv:`, `changed_when: false`, and `check_mode: false`.
- [x] 2.2 Import `verify.yml` at the end of `roles/wireguard_underlay/tasks/main.yml` with `tags: [verify]` and `when: not ansible_check_mode`, and document `ansible-playbook ansible/playbooks/wireguard_underlay.yml --tags verify --ask-vault-pass` and `--skip-tags verify` in `roles/wireguard_underlay/README.md`; verify with `ansible-lint` strict production rules.

## 3. OVN-IC Fabric Verification (`roles/ovn_ic` & `playbooks/ovn_ic.yml`)

- [x] 3.1 Create `ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/ovn_ic/tasks/verify.yml` using native modules (`ansible.builtin.service_facts`, `ansible.builtin.wait_for` on `10.250.0.1:6645/6646`) plus strict `ansible.builtin.command` fallbacks (`ss -tlnH` rejecting `0.0.0.0`/`[::]`/`46.224.174.85` bindings on `6641/6642/6645/6646`, `ovs-vsctl get Open_vSwitch . external_ids`, and `ovn-nbctl list/get NB_Global`); verify all commands use `argv:`, `changed_when: false`, and `check_mode: false`.
- [x] 3.2 Import `verify.yml` at the end of `roles/ovn_ic/tasks/main.yml` with `tags: [verify]` and `when: not ansible_check_mode`, add the `post_tasks:` cross-host `ovn-ic-sbctl --db=tcp:10.250.0.1:6646 show` assertion (`run_once: true`, `delegate_to: "{{ ovn_ic_db_host }}"`, `tags: [verify]`) to `ansible/playbooks/ovn_ic.yml`, and document `--tags verify` / `--skip-tags verify` in `roles/ovn_ic/README.md`; verify with `ansible-lint` strict production rules.

## 4. Static and Live Verification

- [x] 4.1 Run `ansible-playbook --syntax-check ansible/playbooks/wireguard_underlay.yml ansible/playbooks/ovn_ic.yml` and `ansible-lint ansible/playbooks/wireguard_underlay.yml ansible/playbooks/ovn_ic.yml ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/wireguard_underlay/ ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/ovn_ic/` and confirm zero failures and zero warnings under strict production profile.
- [x] 4.2 User runs `ansible-playbook ansible/playbooks/wireguard_underlay.yml --tags verify --ask-vault-pass` and confirms `changed=0` and all WireGuard checks pass against live `wg-ovn`.
- [x] 4.3 User runs `ansible-playbook ansible/playbooks/ovn_ic.yml --tags verify --ask-vault-pass` after applying `deploy-ovn-ic` and confirms `changed=0` and both AZs pass cross-host verification.

## Workflow follow-up

- Archive `ensure-ansible-verify` once live `--tags verify` runs succeed so `openspec/specs/ansible-verification/spec.md` becomes the living standard.
