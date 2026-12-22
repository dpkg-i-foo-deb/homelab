# Proposal

## Why

Connecting `cube-server` (behind residential NAT with no public IP) and `vps-hetzner` (`46.224.174.85`) currently relies on a multi-NIC `vpn-gateway` container (`eth0`–`eth4`) and manual routing across isolated local Incus bridges. Before deploying OVS/OVN-IC for multi-region SDN networking, the hypervisors need a single, encrypted, resilient host-level WireGuard hub-and-spoke underlay that new nodes can join declaratively via Ansible without touching existing bridges or legacy VPN services.

## What Changes

- Introduce a new dedicated Ansible role `dpkg_i_foo_deb.homelab.wireguard_underlay` inside the existing local collection (`ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/`).
- Add a standalone playbook (`ansible/playbooks/wireguard_underlay.yml`) targeting a new `wireguard_underlay` inventory group in `ansible/inventory/production/hosts.yaml` (initially `hetzner-hypervisor` as hub and `cube-hypervisor` as spoke).
- Adopt Ansible best-practice variable organization for this capability using `ansible/inventory/production/group_vars/wireguard_underlay.yml` (shared tunnel topology/tuning) and `ansible/inventory/production/host_vars/<host>/` split into `vars.yml` (non-secret IP, role, endpoint, public key) and Ansible Vault-encrypted `vault.yml` (private key and optional preshared keys).
- Deploy the host-level WireGuard underlay on a dedicated subnet (`10.250.0.0/24`) and dedicated UDP port (`51830`) so it runs cleanly in parallel with the existing `vpn-gateway` Incus proxy devices (`0.0.0.0:51820-51823` → `10.0.252.20:51820-51823`).
- Apply OVN/Geneve-ready reliability configuration: explicit MTU accounting for double encapsulation, `PersistentKeepalive = 25` on NATed spokes, hub IP forwarding + loose `rp_filter`, explicit interface/subnet scoping (never hijacking default routes or out-of-band management IPs), and firewall guidance/verification for UDP `51830` (underlay) and internal-only UDP `6081` (future Geneve).
- Keep the existing `vpn-gateway`, Incus bridge networks, and `ansible/playbooks/site.yml` untouched until the underlay is manually verified and explicitly wired into later changes (OVS/OVN-IC).

## Capabilities

### New Capabilities
- `wireguard-underlay`: Encrypted, hub-and-spoke host-level WireGuard underlay managed declaratively via Ansible, supporting NATed spokes, future node onboarding, Ansible Vault key management, OVN/Geneve-safe MTU and kernel tuning, and non-disruptive coexistence with existing networks.

### Modified Capabilities
<!-- None — this is the first capability spec in this repository. -->

## Impact

- **Ansible inventory & variables**: `ansible/inventory/production/hosts.yaml` (new `wireguard_underlay` group), `ansible/inventory/production/group_vars/wireguard_underlay.yml`, `ansible/inventory/production/host_vars/hetzner-hypervisor/{vars,vault}.yml`, `ansible/inventory/production/host_vars/cube-hypervisor/{vars,vault}.yml`.
- **Ansible role & playbook**: New role `ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/wireguard_underlay/` and playbook `ansible/playbooks/wireguard_underlay.yml`.
- **Hypervisor hosts (when applied later)**: New host-level WireGuard interface (`wg-ovn`, role default `wg0`), `/etc/wireguard/wg-ovn.conf` (mode `0600`), `/etc/sysctl.d/` drop-in for forwarding/loose `rp_filter`/UDP buffers, and `wg-quick@wg-ovn` systemd service (see `design.md`).
- **Coexistence / no breaking changes**: Does not modify `infra/environments/`, existing `10.0.x.0/24` / `10.0.25x.0/24` bridges, `vpn-gateway` (`51820/udp`), `site.yml`, or Woodpecker auto-deploy pipelines.
- **Unblocks follow-up changes**: `deploy-ovn-ic`, `add-parallel-ovn-networks`, and `migrate-workloads`.
