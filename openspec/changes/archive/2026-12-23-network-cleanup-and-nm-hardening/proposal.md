# Proposal

## Why

Following the completed migration of all workload networks onto OVN + OVN-IC (`ovn-workload-migration` and `linux-bridge-2-ovn`) and the retirement of both `transit` bridges and `vpn-gateway` containers, both hypervisors and several containers retain untracked legacy networking artifacts — including confirmed live interfaces (`wg_rescue` on both hypervisors and `wg_admin` on `co-axm1-bastion`) plus manually configured NetworkManager drop-ins created for the former Linux bridges (none of which are tracked in Git). Leaving untracked tunnels, VPNs, routes, routing tables, links, and obsolete NetworkManager rules in place creates drift, obscures failure modes, and risks long-term OVN/OVS instability without needing hypervisor reboots.

## What Changes

- **Live read-only audit (Phase 0):** Collect and `cat` every NetworkManager configuration, legacy bridge rule, WireGuard config/interface, VPN daemon/config, static route, `ip rule`, routing table, firewall table, and competing network daemon state across both hypervisors (`co-axm1-hv-01`, `de-fsn1-hv-01`) and all 16 active system containers. Because zero NetworkManager configs exist in this repository, Phase 0 is the mandatory discovery gate before any removal or rule change.
- **Enforce Ansible + OpenTofu as single source of truth for host/container networking:**
  - Retain only Ansible-tracked WireGuard (`wg-ovn` on hypervisors), Headscale (`vpn` container via `vpn.yml`), OVS/OVN/Incus-managed interfaces (`br-int`, `ovs-system`, `genev_sys_6081`, `ovn-uplink`, `incusovn*`, `veth*`, `tap*`), and physical out-of-band NICs (`enp4s0`, `eth0`, `lo`).
  - Remove untracked/unused WireGuard tunnels (`wg_rescue` on both hypervisors, `wg_admin` on `co-axm1-bastion`, and any other unrecorded `/etc/wireguard/*.conf` or `wg-quick@*` units), unused VPN packages/services/configs, stale static routes, `ip rule`s, custom routing tables, obsolete links, and leftover `nftables`/`iptables` artifacts found during Phase 0.
- **Declarative NetworkManager ↔ OVN/OVS/Geneve/`wg-ovn` coexistence:**
  - Retire obsolete Linux-bridge NetworkManager unmanaged rules discovered in Phase 0.
  - Manage a single explicit, non-clobbering Ansible drop-in (`/etc/NetworkManager/conf.d/90-incus-ovn-unmanaged.conf` using named `[device-*]` sections with `managed=0` rather than overriding `[keyfile] unmanaged-devices`) on every hypervisor running NetworkManager, keeping `br-int`, `ovs-system`, `genev_sys_*`, `ovn-uplink`, `incusovn*`, `veth*`, `tap*`, and `wg-ovn` unmanaged — while never touching physical out-of-band NICs (`enp4s0`, `eth0`).
  - Add read-only `tasks/verify.yml` assertions (following the repository's `AGENTS.md` Ansible verification convention) so future applies automatically catch unmanaged-policy drift, stray WireGuard interfaces, stray `/etc/wireguard/*.conf` files, or competing network managers.
- **Documentation / minor hygiene observations (read-only notes, separate follow-up if needed):**
  - Record pre-existing repo findings spotted during inspection (e.g., stale `dns: ['10.0.2.3']` in `ansible/playbooks/torrent.yml:35`, `br_netfilter` loaded in `incus_server/tasks/modprobe.yml`, and `powertop` on hypervisors) so operators review them explicitly rather than silently mixing unrelated edits.

## Capabilities

### New Capabilities
- `network-state-hygiene`: Establishes Ansible and OpenTofu as the sole source of truth for WireGuard tunnels, VPN services, static routes, policy-routing rules/tables, and virtual network links across both hypervisors and all active system containers, removing untracked legacy artifacts with zero loss of out-of-band access.
- `hypervisor-nm-ovn-coexistence`: Audits live NetworkManager/network-stack configurations on both hypervisors, retires obsolete Linux-bridge rules, and enforces declarative, composable unmanaged-device policies plus read-only verification so NetworkManager never interferes with OVN, OVS, Geneve, Incus uplinks, or `wg-ovn`.

### Modified Capabilities
- *(None — existing `wireguard-underlay`, `ovn-ic-fabric`, `incus-ovn-integration`, and `ovn-remaining-networks-migration` specs stay intact and are strictly protected as the allowed baseline.)*

## Impact

- **Branch:** `feat/network-cleanup` (branched from `feat/ovn-ic` at `1e933c3`, keeping `main` and Woodpecker auto-deploy untouched).
- **Expected Ansible additions (on apply):** New/extended role tasks (e.g., `network_hygiene` role or extensions inside `incus_server` + `base` + `wireguard_underlay` `tasks/verify.yml`) plus hypervisor NetworkManager template and playbook wiring in `ansible/playbooks/hypervisor.yml` / `site.yml`.
- **Expected OpenTofu impact:** None required (read-only confirmation that `ovn-uplink` and OVN networks remain drift-free).
- **Out-of-scope (explicitly preserved / deferred):**
  - Re-creating the rescue WireGuard VPN (future OpenSpec change).
  - Headscale (`de-fsn1-vpn`) deployment/config (`ansible/playbooks/vpn.yml`).
  - Removing disposable `ovn-test-co` / `ovn-test-de` containers (separate cleanup task).
  - Renaming `co-axm1` `reverse_proxy` → `dmz`, subnet renumbering, OVN Network ACLs, or modifying `enp4s0` / `eth0` out-of-band addressing.
  - Editing `ansible/playbooks/torrent.yml` (`10.0.2.3`) or `powertop` settings unless explicitly approved during apply.
