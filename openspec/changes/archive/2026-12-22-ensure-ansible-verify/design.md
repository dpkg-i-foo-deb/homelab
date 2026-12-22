# Design

## Context

See [proposal.md](proposal.md) for motivation. Current repo state:

- `dpkg_i_foo_deb.homelab.wireguard_underlay` and `dpkg_i_foo_deb.homelab.ovn_ic` already perform pre-flight `assert` checks and pass `ansible-lint` (`profile: production`, `strict: true`).
- Neither role currently has a post-apply `tasks/verify.yml` file to prove runtime health (handshake, DF MTU ping, strict socket binding, OVN-IC AZ registration).
- `AGENTS.md` documents safety rules and lint conventions, but not the verification-task pattern.

## Goals / Non-Goals

**Goals:**
- Make `wireguard_underlay` and `ovn_ic` self-verifying automatically on every apply (and standalone via `--tags verify`, skippable via `--skip-tags verify`) with zero side effects (`changed=0`).
- Maximize use of native Ansible modules (`ansible.builtin.*`) and restrict `ansible.builtin.command` strictly to tool-specific checks with `argv:`, `changed_when: false`, and `check_mode: false`.
- Solve the multi-host chicken-and-egg problem by putting cross-AZ `ovn-ic-sbctl show` inside `post_tasks:` (`run_once: true`).
- Codify the convention in `AGENTS.md` for all future roles.

**Non-Goals:**
- Running verification during `--check` mode (guarded by `when: not ansible_check_mode`).
- Modifying any existing service configuration, ports, firewall rules, or Incus settings.
- Replacing `ansible-lint` or adding external Molecule/test-container dependencies.

## Decisions

### 1. Default-On `tags: [verify]` Pattern
- Import `verify.yml` at the end of `tasks/main.yml`:
  ```yaml
  - name: Verify deployed runtime state
    ansible.builtin.import_tasks: verify.yml
    tags:
      - verify
    when: not ansible_check_mode
  ```
- **Why `tags: [verify]` (without `never`)?** Normal runs verify automatically so drift or broken runtime state is caught immediately. Operators can still run **only** checks via `--tags verify` or bypass them during maintenance/outages via `--skip-tags verify`.
- **Caveat on `import_tasks` + `tags` + `when`**: With `import_tasks`, `when` and `tags` are applied statically to every task inside `verify.yml` — guaranteeing `--tags verify`, `--skip-tags verify`, and `--check` all behave consistently.

### 2. Native Module vs. `ansible.builtin.command` Matrix

| Check | Role | Module Used | Native or Fallback |
| :--- | :--- | :--- | :--- |
| Service active & enabled (`wg-quick@wg-ovn`, `openvswitch-switch`, `ovn-*`) | Both | `ansible.builtin.service_facts` | **Native** |
| Config file owner `root:root` & mode `0600` (`/etc/wireguard/wg-ovn.conf`) | `wireguard_underlay` | `ansible.builtin.stat` | **Native** |
| Sysctl runtime values (`rp_filter == 2`, hub `ip_forward == 1`) | `wireguard_underlay` | `ansible.builtin.slurp` (`/proc/sys/...`) | **Native** |
| Interface IP & MTU (`wg-ovn` = `1420`, `10.250.0.x`) | `wireguard_underlay` | `ansible.builtin.setup` (`gather_subset: ['!all', '!min', 'network']`) | **Native** |
| `IC-NB` (`6645`) & `IC-SB` (`6646`) reachable on `10.250.0.1` | `ovn_ic` | `ansible.builtin.wait_for` | **Native** |
| Active handshake (`wg show <iface> latest-handshakes`) | `wireguard_underlay` | `ansible.builtin.command` (`argv:`, `changed_when: false`, `check_mode: false`) | Fallback |
| Unfragmented DF ping (`ping -M do -s <wg_mtu-28> -c 3 <hub_ip>`) | `wireguard_underlay` | `ansible.builtin.command` (`argv:`, `changed_when: false`, `check_mode: false`) | Fallback |
| No public binding on `6641/6642/6645/6646` (`ss -tlnH`) | `ovn_ic` | `ansible.builtin.command` (`argv:`, `changed_when: false`, `check_mode: false`) | Fallback |
| OVS `external_ids` & `NB_Global` values | `ovn_ic` | `ansible.builtin.command` (`argv:`, `changed_when: false`, `check_mode: false`) | Fallback |
| Cross-host AZ & chassis registration (`ovn-ic-sbctl show`) | `ovn_ic.yml` `post_tasks:` | `ansible.builtin.command` (`argv:`, `changed_when: false`, `check_mode: false`, `run_once: true`, `delegate_to: "{{ ovn_ic_db_host }}"`) | Fallback |

### 3. `ansible.builtin.setup` Fact Key Normalization
- Linux interface names with hyphens (e.g., `wg-ovn`) appear in `ansible_facts` with underscores (`wg_ovn`). Compute the key via `wg_interface | replace('-', '_')` when reading `ansible_facts[iface_fact]['mtu']` and `ansible_facts[iface_fact]['ipv4']['address']`.

### 4. Dynamic `ss -tlnH` Public Exposure Check
- On `ovn_ic_db`, parse `ss -tlnH` output lines checking local-address:port tokens for ports `6641`, `6642`, `6645`, `6646`:
  - Fail if any line binds `0.0.0.0:<port>`, `*:<port>`, `[::]:<port>`, or `<ansible_host>:<port>` (e.g., `46.224.174.85:<port>`).
  - Pass only when `6645` and `6646` bind exclusively to `10.250.0.1`.

### 5. Cross-Host Verification in `post_tasks:`
- Place the `ovn-ic-sbctl --db=tcp:10.250.0.1:6646 show` check in `ansible/playbooks/ovn_ic.yml` `post_tasks:` with `run_once: true`, `delegate_to: "{{ ovn_ic_db_host }}"`, `tags: [verify]`, and `when: not ansible_check_mode` so it only executes after **all** hosts in `ovn_ic_az` have converged.
- Assert every `hostvars[h]['ovn_az_name']` and every hostname `h` in `groups['ovn_ic_az']` appears in `ovn-ic-sbctl show`.

## Risks / Trade-offs

- **[Risk] `ansible_facts` interface naming mismatch with hyphens** → Mitigation: Normalize with `replace('-', '_')` and include a clear `fail_msg` printing expected vs actual interface key.
- **[Risk] `ping` returns non-zero when called during transient packet loss** → Mitigation: Send `-c 3 -W 5` so a single dropped ICMP frame over a ~200 ms transatlantic link doesn't cause a spurious failure; check `rc == 0` and `0% packet loss`? Actually `ping -c 3` exits `0` if at least 1 reply arrives, so assert `' 0% packet loss' in stdout` for strictness (only runs when user explicitly invokes `--tags verify`!).
- **[Risk] `ansible-lint` strict rule flagging `command` tasks** → Mitigation: Always use list-form `argv:`, explicit `changed_when: false`, `check_mode: false`, and zero shell pipes.

## Migration Plan

1. Add `tasks/verify.yml` and import hook to `roles/wireguard_underlay/`.
2. Add `tasks/verify.yml` and import hook to `roles/ovn_ic/`, plus `post_tasks:` block in `ansible/playbooks/ovn_ic.yml`.
3. Update both role `README.md` files and `AGENTS.md` with the verification convention and `--tags verify` command.
4. Validate statically with `ansible-playbook --syntax-check` and `ansible-lint` (`profile: production`, `strict: true`).
5. Run live `--tags verify` against `wireguard_underlay.yml` (already live!) and `ovn_ic.yml` (after applying `deploy-ovn-ic`).
6. **Rollback**: Simply remove `tasks/verify.yml` and the `import_tasks` line; runtime hosts are never modified by verify tasks.
