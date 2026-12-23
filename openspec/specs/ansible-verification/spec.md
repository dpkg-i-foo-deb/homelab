# ansible-verification Specification

## Purpose

Defines the repository-wide convention for read-only, always-on post-apply Ansible verification tasks (`tasks/verify.yml`, skippable via `--skip-tags verify` and skipped in `--check` mode) and applies it to the `wireguard_underlay` and `ovn_ic` roles so operators can actively prove runtime health, MTU integrity, and underlay-only database exposure on every deployment.

## Requirements

### Requirement: Default-on read-only role verification structure
Ansible roles that manage critical infrastructure services SHALL provide a read-only `tasks/verify.yml` file imported from `tasks/main.yml` with `tags: [verify]` and guarded against check mode (`when: not ansible_check_mode`).

#### Scenario: Normal deploy runs verification automatically
- **WHEN** an operator runs a playbook without `--skip-tags verify` (and not in `--check` mode)
- **THEN** convergence tasks execute followed automatically by read-only runtime verification tasks reporting zero changed tasks

#### Scenario: Operator skips verification optionally
- **WHEN** an operator runs a playbook with `--skip-tags verify`
- **THEN** convergence tasks execute and runtime verification checks are skipped

#### Scenario: Explicit verify run executes only checks without modifying state
- **WHEN** an operator runs a playbook with `--tags verify`
- **THEN** only read-only verification tasks execute and report zero changed tasks

#### Scenario: Check mode safely skips runtime verification
- **WHEN** an operator runs a playbook with `--check` (with or without `--tags verify`)
- **THEN** runtime assertions are skipped instead of failing against unapplied state

### Requirement: Native Ansible modules preferred with strict command fallback
Verification tasks SHALL use native Ansible modules (`ansible.builtin.*` / `ansible.posix.*`) whenever a native capability exists, and SHALL use `ansible.builtin.command` only as a fallback using `argv:`, `changed_when: false`, and `check_mode: false`.

#### Scenario: Native modules cover services, files, sysctl, TCP reachability, and interface facts
- **WHEN** verifying service status, file ownership/permissions, `/proc/sys` values, TCP socket reachability, or network interface MTU and IPv4 address
- **THEN** tasks use `ansible.builtin.service_facts`, `ansible.builtin.stat`, `ansible.builtin.slurp`, `ansible.builtin.wait_for`, and `ansible.builtin.setup` network facts instead of shelling out

#### Scenario: Command fallback follows strict linting hygiene
- **WHEN** no native module can inspect tool-specific state (WireGuard handshakes, DF MTU ping, socket bind addresses, OVS/OVN databases)
- **THEN** tasks invoke `ansible.builtin.command` with list-form `argv:`, `changed_when: false`, and `check_mode: false`, passing `ansible-lint` strict production rules

### Requirement: WireGuard underlay runtime verification
The `wireguard_underlay` verification suite SHALL confirm service health, config permissions, kernel forwarding/RPF settings, `wg-ovn` MTU and IP assignment, active peer handshakes, and unfragmented full-MTU spoke-to-hub traversal.

#### Scenario: Full-MTU DF traversal passes
- **WHEN** `wireguard_underlay` verification runs on a spoke node
- **THEN** it pings the hub underlay IP with Don't Fragment set and payload `wg_mtu - 28` (1392 bytes for MTU 1420) and fails if packet loss occurs

#### Scenario: Handshake and security checks pass
- **WHEN** `wireguard_underlay` verification runs on hub and spoke nodes
- **THEN** it confirms `wg-quick@wg-ovn` is active/enabled, `/etc/wireguard/wg-ovn.conf` is `root:root` mode `0600`, `rp_filter` is `2` (and `ip_forward` is `1` on hub), and `wg show wg-ovn latest-handshakes` reports a non-zero handshake

### Requirement: OVN-IC runtime and cross-AZ verification
The `ovn_ic` verification suite SHALL confirm local service health, strict `10.250.0.1` listener binding for `IC-NB`/`IC-SB`, OVS `external_ids`, `NB_Global` AZ/route-exchange flags, and cross-host AZ registration after all hosts converge.

#### Scenario: Public exposure of OVSDB ports is rejected
- **WHEN** `ovn_ic` verification runs on the `ovn_ic_db` host (`de-fsn1-hv-01`)
- **THEN** it verifies ports `6645` and `6646` accept connections on `10.250.0.1` and fails if `ss -tlnH` shows `6641`, `6642`, `6645`, or `6646` bound to `0.0.0.0`, `[::]`, or `46.224.174.85`

#### Scenario: Cross-host AZ registration verified after convergence
- **WHEN** `ovn_ic.yml` finishes running across all `ovn_ic_az` hosts with `--tags verify`
- **THEN** a `post_tasks` check (`run_once: true`) runs `ovn-ic-sbctl show` and asserts every AZ in `ovn_ic_az` and its chassis hostname appear registered

### Requirement: Repository convention documented in AGENTS.md
`AGENTS.md` SHALL document the verification task convention so future Ansible roles follow the same native-first, strict `ansible.builtin.command`, opt-in `verify` tag pattern.

#### Scenario: AGENTS.md includes verification standard
- **WHEN** a contributor or agent reads `AGENTS.md`
- **THEN** it states the `tasks/verify.yml` pattern, `tags: [verify]` (skippable via `--skip-tags verify`), native-module-first rule, and `argv:` / `changed_when: false` fallback requirement
