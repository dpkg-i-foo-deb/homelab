# Design

## Context

See [proposal.md](proposal.md) for motivation. Observed repository constraints that shape this design:

- **Hypervisors**: `hetzner-hypervisor` (`46.224.174.85`, public IP) and `cube-hypervisor` (`192.168.8.10`, residential NAT).
- **Port collision hazard discovered in repo**: `infra/environments/vps-hetzner/default/system-containers/vpn-gateway.tofu` lines 65–107 bind `udp:0.0.0.0:51820`, `51821`, `51822`, and `51823` on `hetzner-hypervisor` via Incus proxy devices (`wg_proxy`, `wg_mon`, `wg_mgmt`, `wg_admin`) to `10.0.252.20:51820-51823`. The new host-level underlay **cannot** bind any port in `51820–51823/udp`.
- **Existing subnets**: `cube-server` uses `10.0.0.1/24`–`10.0.8.1/24` (plus LAN `192.168.8.0/24`); `vps-hetzner` uses `10.0.251.1/24`–`10.0.254.1/24`.
- **Existing Ansible collection & tuning**: Roles live under `ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/`. `roles/incus_server/tasks/sysctl.yml` already sets `net.core.rmem_max` and `net.core.wmem_max` to `7500000` in `/etc/sysctl.d/99-network-tuning.conf`, and `roles/base/tasks/ip_forward.yml` sets `net.ipv4.ip_forward = 1` in `/etc/sysctl.d/net.conf`.
- **Existing vars layout**: `ansible/playbooks/group_vars/all.yml` currently holds all vault secrets in one flat file; `ansible/inventory/production/` has no `group_vars/` or `host_vars/` yet.
- **Linting & CI**: `.ansible-lint` enforces `profile: production` and `strict: true`. `ansible/playbooks/site.yml` auto-deploys from `main` via `.woodpecker/deploy-site.yml`.

## Goals / Non-Goals

**Goals:**
- Provide a clean, reusable, production-linted `dpkg_i_foo_deb.homelab.wireguard_underlay` Ansible role using `inventory/production/group_vars/` and `host_vars/<host>/{vars,vault}.yml`.
- Deliver rock-solid WireGuard reliability tuned for a future **OVN/OVS Geneve** overlay (`ovn-encap-ip` will bind to each host's `10.250.0.x` address).
- Make adding future nodes (extra home servers, cloud VPS nodes, witness nodes) a purely declarative inventory + `host_vars` addition.
- Keep zero risk to existing `vpn-gateway`, Incus bridges, and out-of-band hypervisor SSH/Incus API access.

**Non-Goals:**
- Installing or configuring Open vSwitch, OVN, or OVN-IC (handled in the follow-up `deploy-ovn-ic` change).
- Replacing or migrating the legacy `vpn-gateway` Incus container or `headscale` server.
- Routing general internet traffic (`0.0.0.0/0`) or existing `10.0.x.0/24` / `10.0.25x.0/24` subnets over WireGuard directly (OVN-IC handles overlay routing in later changes).
- Committing real private keys or automatically generating/committing unencrypted key material (the user supplies encrypted keys via `ansible-vault`).
- Wiring into `ansible/playbooks/site.yml` or Woodpecker CI during this initial change.

## Decisions

### 1. Topology, Port, and Subnet
- **Hub-and-spoke** over interface `wg-ovn` (role default stays `wg0`, overridden in `group_vars/wireguard_underlay.yml` for clarity):
  - `hetzner-hypervisor` — `wg_role: hub`, `10.250.0.1/24`, endpoint `46.224.174.85:51830`
  - `cube-hypervisor` — `wg_role: spoke`, `10.250.0.2/24`, no inbound endpoint required
  - Future spokes — `10.250.0.3/24`, `10.250.0.4/24`, …
- **UDP port `51830`**: Avoids colliding with all four existing `vpn-gateway` proxy devices on `0.0.0.0:51820-51823`.
- **Subnet `10.250.0.0/24`**: Clean `/24` immediately adjacent to VPS ranges (`251–254`) with zero overlap with `cube-server` (`0–8`), `vps-hetzner` (`251–254`), or LAN (`192.168.8.0/24`).
- **AllowedIPs scoping**:
  - On each **spoke**: the hub peer uses `AllowedIPs = 10.250.0.0/24` (reaches the hub and all other spokes via the hub without ever touching `0.0.0.0/0` or existing LAN/bridge routes).
  - On the **hub**: each spoke peer uses `AllowedIPs = <spoke_wg_ip>/32` (exact match per spoke for strict cryptokey routing).
- *Alternative considered*: Full mesh. Rejected because only `hetzner-hypervisor` has a reachable public IP; spokes behind residential NAT cannot reliably accept direct inbound handshakes from each other.

### 2. Variable Layout & Ansible Vault Best Practices
Place new variables adjacent to inventory (standard Ansible precedence) rather than adding more secrets to `ansible/playbooks/group_vars/all.yml`:

```text
ansible/inventory/production/
├── hosts.yaml                             # adds wireguard_underlay group
├── group_vars/
│   └── wireguard_underlay.yml             # wg_interface, wg_port, wg_subnet, wg_mtu, wg_keepalive, wg_hub_host
└── host_vars/
    ├── hetzner-hypervisor/
    │   ├── vars.yml                       # wg_role, wg_address, wg_public_key, wg_endpoint
    │   └── vault.yml                      # encrypted: vault_wg_private_key, optional vault_wg_preshared_keys
    └── cube-hypervisor/
        ├── vars.yml                       # wg_role, wg_address, wg_public_key
        └── vault.yml                      # encrypted: vault_wg_private_key, optional vault_wg_preshared_keys
```

- **Why split `vars.yml` and `vault.yml`?** Non-secret topology and public keys remain readable in git diffs and code reviews, while private keys and optional preshared keys stay fully encrypted with `ansible-vault`. A future node only needs one new directory under `host_vars/`.
- **Optional PSKs**: If `vault_wg_preshared_keys[<peer_name>]` is defined, the template renders `PresharedKey = ...` for that peer (post-quantum symmetric hardening per WireGuard's design).
- **Fail-fast validation**: Use `ansible.builtin.assert` at the start of the role to verify `vault_wg_private_key` (non-empty) and peer `wg_public_key` values are defined before modifying `/etc/wireguard/wg-ovn.conf`. Provide commented/placeholder-safe `vars.yml` + documented `ansible-vault create` instructions so no plaintext secrets ever enter git.
- *Alternative considered*: Extending `ansible/playbooks/group_vars/all.yml`. Rejected to avoid making an already-crowded global file messier and exposing unrelated host secrets across plays.

### 3. `wg-quick@wg-ovn` vs. `systemd-networkd`
- **Decision**: Use **`wg-quick@wg-ovn`** (`wireguard-tools` package) with `SaveConfig = false` and standard kernel WireGuard module. Role default `wg_interface` remains `wg0` for reusability, while `group_vars/wireguard_underlay.yml` sets `wg_interface: wg-ovn`.
- **Rationale**:
  - First-class, ubiquitous on Debian/Ubuntu hypervisors.
  - `SaveConfig = false` guarantees Ansible remains the single source of truth.
  - Easy live peer updates via `wg syncconf wg-ovn <(wg-quick strip wg-ovn)` in a handler so adding a new spoke later **does not drop** existing tunnels or future Geneve sessions.
- **Important**: Do **not** embed `PostUp`/`PreUp` `sysctl` or firewall scripts inside `wg-ovn.conf`; manage kernel parameters declaratively in `/etc/sysctl.d/90-wireguard-underlay.conf` so responsibilities stay separated.
- *Alternative considered*: `systemd-networkd` (`.netdev` + `.network`). Better when the entire host networking stack is already managed by `networkd`, which is not currently the case here; `wg-quick` is simpler to inspect, debug, and sync without rewriting host networking.

### 4. MTU Math & Encapsulation Overhead (OVN/Geneve Ready)
Assuming a standard `1500`-byte physical underlay MTU:

| Layer | Overhead (IPv4 outer) | Overhead (IPv6 outer) |
| :--- | :--- | :--- |
| WireGuard (Outer IP + UDP + WG hdr + Poly1305) | 60 bytes | 80 bytes |
| OVN Geneve (Eth + IP + UDP + Geneve base + 8B OVN opt) | ~58 bytes | ~78 bytes (IPv6 outer) |
| **Combined** | **~118 bytes** | **~138 bytes** (IPv4 WG over IPv6 / IPv6 Geneve) |

- **WireGuard `wg-ovn` MTU**: **`1420`** (default in `group_vars/wireguard_underlay.yml`).
  - Confirmed `cube-server` uses standard Ethernet handoff (no PPPoE; `1500` MTU), so `1420` fits safely inside both IPv4 (`1500 - 60 = 1440`) and IPv6 (`1500 - 80 = 1420`) physical paths.
- **Downstream OVN logical network target (for the next change)**: `1420 - 58 = 1362` → round conservatively to **`1360`** (still keeping `wg_mtu` configurable per environment in case a future node has a lower-MTU uplink). TCP MSS clamping (`MTU - 40`, e.g., `1320` for `1360` MTU) will be applied on OVN gateways / router ports in the follow-up change.
- **Verification test**: `ping -M do -s 1392 10.250.0.1` from `cube-hypervisor` confirms a full `1420`-byte IPv4 packet (`1392 + 20 IP + 8 ICMP`) traverses WireGuard unfragmented.

### 5. Kernel Tuning, Offloading & Firewall Posture
- **Dedicated drop-in `/etc/sysctl.d/90-wireguard-underlay.conf`**:
  - On **hub** (`wg_role == 'hub'`): `net.ipv4.ip_forward = 1` (matches `roles/base/tasks/ip_forward.yml` idempotently).
  - On **all underlay nodes**: `net.ipv4.conf.all.rp_filter = 2`, `net.ipv4.conf.default.rp_filter = 2`, and `net.ipv4.conf.{{ wg_interface }}.rp_filter = 2` (loose mode avoids silently dropping asymmetric/hub-routed spoke-to-spoke packets).
  - **Do not** duplicate `net.core.rmem_max`/`wmem_max` (`7500000`) already managed by `roles/incus_server/tasks/sysctl.yml` in `/etc/sysctl.d/99-network-tuning.conf`.
- **GRO / GSO offloading**: Keep NIC/tunnel defaults during underlay bring-up; document `ethtool -K wg-ovn gro off` as the first diagnostic toggle during the OVN Geneve load test if unexpected packet truncation/drops occur with nested UDP encapsulation.
- **Firewall posture**:
  - Neither hypervisor currently runs a local host firewall (`nftables`/`ufw`); ingress on `hetzner-hypervisor` is controlled manually via the Hetzner Cloud Firewall.
  - External underlay port: open **`51830/udp`** inbound manually in the Hetzner Cloud Firewall for `hetzner-hypervisor`.
  - Internal future ports: Geneve (`6081/udp`) and OVN-IC (`6645/tcp`, `6646/tcp`) MUST remain closed on the Hetzner Cloud Firewall — they travel strictly inside `wg-ovn`.
  - No host-level firewall rules are added by this role (and hub `wg-ovn → wg-ovn` forwarding works without extra rules when there is no local firewall).

### 6. Live Reload Without Dropping Tunnels
- Config changes on `wg-ovn.conf` notify a handler that uses `wg syncconf wg-ovn <(wg-quick strip wg-ovn)` when `wg-ovn` is already up (falling back to starting `wg-quick@wg-ovn` if stopped), and restarts only if `MTU`/interface creation requires it.

## Risks / Trade-offs

- **[Risk] Double-encapsulation PMTUD black holes** → Mitigation: Explicit `MTU = 1420` on `wg-ovn`, `ping -M do -s 1392` check as part of verification, and documented `1360` MTU + MSS clamping requirement for the upcoming OVN change.
- **[Risk] Hetzner Cloud Firewall blocks `51830/udp`** → Mitigation: Explicit manual checklist step in `tasks.md` to open `51830/udp` inbound in the Hetzner Cloud Firewall before apply.
- **[Risk] Adding a spoke whose `vault.yml` isn't created yet breaks hub play** → Mitigation: Hub peer loop asserts every member of `wireguard_underlay` has a non-empty `wg_public_key`, failing cleanly before modifying live config.
- **[Risk] Accidental secret leak in git or CI logs** → Mitigation: `no_log: true` on template task, mode `0600`, `vault.yml` encrypted via `ansible-vault`, and `vars.yml` strictly non-secret.
- **[Risk] `cube-server` dynamic residential IP changes** → Mitigation: Hub does **not** pin a static `Endpoint` for spokes; WireGuard updates the spoke's roaming endpoint automatically on each authenticated packet kept alive by `PersistentKeepalive = 25`.

## Migration Plan

1. User generates WireGuard keypairs on each host (or offline) and stores private keys (+ optional PSKs) in `ansible/inventory/production/host_vars/<host>/vault.yml` using `ansible-vault`, and public keys in `vars.yml`.
2. Run `ansible-lint` and `ansible-playbook --syntax-check ansible/playbooks/wireguard_underlay.yml`.
3. Run `ansible-playbook --check --diff ansible/playbooks/wireguard_underlay.yml` against `hetzner-hypervisor` and `cube-hypervisor` to inspect changes safely.
4. Apply the playbook manually (after opening `51830/udp` inbound in the Hetzner Cloud Firewall for `hetzner-hypervisor`).
5. Verify handshake (`wg show`), reachability (`ping 10.250.0.1` / `10.250.0.2`), and unfragmented MTU (`ping -M do -s 1392 10.250.0.1`).
6. Confirm existing `vpn-gateway` (`51820-51823/udp`), Incus bridges, and SSH/Incus API access remain unaffected.
7. **Rollback**: Stop and disable `wg-quick@wg-ovn` (`systemctl disable --now wg-quick@wg-ovn`) and remove `/etc/sysctl.d/90-wireguard-underlay.conf`. Zero impact on existing workloads or bridges.
