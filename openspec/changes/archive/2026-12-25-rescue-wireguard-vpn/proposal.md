# Proposal: Rescue WireGuard VPN (`wg-rescue`)

## Why

Direct SSH access to `co-axm1-hv-01` (behind residential NAT) and `de-fsn1-hv-01` is currently fragile or unavailable whenever the operator is off-LAN or when reverse-proxy / OVN / `wg-ovn` services are degraded. Since the legacy `vpn-gateway` `wg_admin` and untracked `wg_rescue` tunnels were retired during network cleanup, there is no independent, declarative, encrypted management path directly to both hypervisors from an operator mobile device (Android tablet).

## What Changes

- **New independent host-level WireGuard mesh (`wg-rescue`, subnet `10.255.0.0/24`, UDP `51820`)**:
  - **Hub:** `de-fsn1-hv-01` (`46.224.174.85:51820`, tunnel IP `10.255.0.1/24`).
  - **Spoke (hypervisor):** `co-axm1-hv-01` (tunnel IP `10.255.0.2/24`, `PersistentKeepalive = 25` for residential NAT).
  - **Spoke (roaming client):** Android tablet (placeholder name `tab-admin-01`, tunnel IP `10.255.0.100/24`, `PersistentKeepalive = 25`; admin clients start at `.100` to leave `.1–.99` for infrastructure nodes).
  - Completely isolated from `wg-ovn` (`51830/udp`, `10.250.0.0/24`) — separate interface, port, subnet, and keypairs — so an OVN or `wg-ovn` outage never locks out rescue SSH.
  - Strictly scoped routing (`AllowedIPs = 10.255.0.0/24` on spokes, `<peer_ip>/32` on hub; `0.0.0.0/0` forbidden).
- **Zero-private-key-in-git client onboarding**:
  - Hypervisor private keys live in Ansible Vault (`host_vars/<host>/vault.yml`).
  - Android tablet keypair is generated directly inside the WireGuard Android app (only its public key is committed in Ansible vars).
- **New owning Ansible role + playbook**:
  - `roles/wireguard_rescue` (with `tasks/verify.yml`) and `ansible/playbooks/wireguard_rescue.yml` targeting `wireguard_rescue` (`hypervisors`).
  - Distinct NetworkManager unmanaged drop-in (`/etc/NetworkManager/conf.d/91-wireguard-rescue-unmanaged.conf`).
- **Coexistence updates to existing roles**:
  - Allow-list `wg-rescue` (`wg-rescue.conf`, `wg-quick@wg-rescue.service`) in `roles/wireguard_underlay/tasks/verify.yml` without relaxing hygiene against unknown tunnels.
  - Keep port `51820` in `roles/ovn_ic/defaults/main.yml` (`ovn_forbidden_ports`) and `roles/wireguard_underlay/tasks/main.yml` (so `wg-ovn` and OVN never touch the rescue VPN port).
- **Living documentation**: Update `README.md` Mermaid diagrams and reference tables once implemented.

## Capabilities

### New Capabilities
- `rescue-wireguard-vpn`: Independent, Ansible-managed host-level WireGuard hub-and-spoke VPN (`wg-rescue`) providing direct SSH access to both hypervisors from roaming operator clients.

### Modified Capabilities
- `network-state-hygiene`: Expand hypervisor WireGuard allow-list from *only `wg-ovn`* to *only Ansible-managed interfaces (`wg-ovn` and `wg-rescue`)*.

## Impact

- **Hosts touched:** `de-fsn1-hv-01` (hub) and `co-axm1-hv-01` (spoke). No system containers, Incus bridges, OVN networks, or `wg-ovn` tunnels are modified or restarted.
- **Ports:** Opens/binds **UDP `51820`** on `de-fsn1-hv-01` (reclaimed from the destroyed legacy `vpn-gateway`; does not collide with `wg-ovn` on `51830/udp`).
- **Out-of-band safety:** Preserves existing direct SSH (`192.168.8.10`, `46.224.174.85`) and default routes.
- **Future synergy (out of scope here):** Establishes consistent OVN-independent hypervisor IPs (`10.255.0.1`, `10.255.0.2`) that later ROADMAP tasks can reuse for the GL.iNet router (`192.168.8.1`) and Termix hypervisor registration.
