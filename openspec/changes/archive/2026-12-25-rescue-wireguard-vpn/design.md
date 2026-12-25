# Design: Rescue WireGuard VPN (`wg-rescue`)

## 1. Port & Subnet Audit (Verified Against Repository)

All existing host-level ports and WireGuard references were searched across `infra/` and `ansible/`:

| Resource | Existing Allocation | Status |
|---|---|---|
| `51820–51823/udp` | Retired legacy `vpn-gateway` proxy ports (machines destroyed) | **Reclaimed** (`51820/udp` used for `wg-rescue`; kept in `ovn_forbidden_ports` and `wireguard_underlay` guard) |
| `51830/udp` | `wg-ovn` hub on `de-fsn1-hv-01` (`46.224.174.85:51830`) | Active |
| `80`, `443` | `incus_network_forward` → `reverse-proxy` (Caddy) on both sites | Active |
| `6645`, `6646` | OVN-IC NB/SB DBs (bound strictly to `10.250.0.1`) | Active |
| **`51820/udp`** | **Proposed `wg-rescue` hub on `de-fsn1-hv-01` (`46.224.174.85:51820`)** | **Reclaimed & free** *(confirm live with `ss -lunp` + Hetzner Cloud Firewall in Phase 0)* |

| Subnet | Allocation |
|---|---|
| `10.0.0.0/21` / `10.0.x.0/24` | `co-axm1` OVN networks |
| `10.0.251.0/22` / `10.0.25x.0/24` | `de-fsn1` OVN networks |
| `10.240.0.0/24` | `co-axm1` `ovn-uplink` |
| `10.250.0.0/24` | `wg-ovn` underlay (`de-fsn1-hv-01` `.1`, `co-axm1-hv-01` `.2`) |
| `192.168.8.0/24` | `co-axm1` home LAN |
| **`10.255.0.0/24`** | **Proposed `wg-rescue` subnet (non-overlapping)** |

## 2. Topology & Addressing

```text
  Android Tablet (tab-admin-01, 10.255.0.100/24)
                 │  UDP 51820 (Keepalive 25s)
                 ▼
  de-fsn1-hv-01 [HUB] (46.224.174.85:51820, 10.255.0.1/24)
                 ▲
                 │  UDP 51820 (Keepalive 25s)
  co-axm1-hv-01 [SPOKE] (NATed, 10.255.0.2/24)
```

| Peer | Role | Tunnel IP | AllowedIPs (on hub) | AllowedIPs (on peer) | Key Storage |
|---|---|---|---|---|---|
| `de-fsn1-hv-01` | Hub | `10.255.0.1/24` | — | — | Private key in `host_vars/de-fsn1-hv-01/vault.yml` (`vault_wg_rescue_private_key`) |
| `co-axm1-hv-01` | Spoke (hypervisor) | `10.255.0.2/24` | `10.255.0.2/32` | `10.255.0.0/24` | Private key in `host_vars/co-axm1-hv-01/vault.yml` (`vault_wg_rescue_private_key`) |
| `tab-admin-01` *(placeholder)* | Spoke (roaming client) | `10.255.0.100/24` | `10.255.0.100/32` | `10.255.0.0/24` | Keypair generated **on the Android tablet**; only public key in `group_vars/wireguard_rescue.yml` |

Address allocation convention for future growth:
- `.1`–`.99`: Infrastructure hosts (`de-fsn1-hv-01` = `.1`, `co-axm1-hv-01` = `.2`, future GL.iNet router = `.3`, future hypervisors/nodes = `.4`–`.99`).
- `.100`–`.254`: Operator/admin roaming client devices (`tab-admin-01` = `.100`).

## 3. Why a Separate Role (`roles/wireguard_rescue`) Instead of Reusing `roles/wireguard_underlay`

1. **Blast-radius isolation:** Editing rescue client peers must never risk regenerating or disrupting `wg-ovn` (which carries live OVN-IC Geneve traffic).
2. **Different peer model:** `wg-ovn` only connects Ansible-managed hosts in `hosts.yaml`; `wg-rescue` additionally manages **roaming client peers** (Android tablet) that Ansible never SSHes into.
3. **Separate NetworkManager drop-in:** `roles/wireguard_rescue` writes `/etc/NetworkManager/conf.d/91-wireguard-rescue-unmanaged.conf` with section `[device-wireguard-wg-rescue]`, leaving `90-wireguard-unmanaged.conf` untouched.

## 4. Technical Details

- **Interface & systemd unit:** `wg-rescue`, `/etc/wireguard/wg-rescue.conf` (`root:root`, `0600`), `wg-quick@wg-rescue.service`.
- **MTU:** `1420` (no Geneve overlay runs on `wg-rescue`).
- **Hub routing:** `net.ipv4.ip_forward = 1` (already enabled by `wg-ovn` on `de-fsn1-hv-01`; asserted in `verify.yml`) and `rp_filter = 2` (loose mode).
- **Live reloads:** Handler uses `wg syncconf` (only restarts if the unit isn't running) so adding/renaming a tablet peer never drops active SSH sessions.
- **No `0.0.0.0/0`:** Pre-flight assert rejects `0.0.0.0/0` in both subnet and client configs so the Android tablet keeps normal internet access and hypervisors keep normal default routes.
- **Tablet DNS:** Omit `DNS =` in the Android WireGuard profile so the tablet uses its own DNS and never depends on homelab DNS servers being up during a rescue.
- **Optional hardening (PSK):** Support optional `vault_wg_rescue_client_psks` map for post-quantum preshared keys per client.

## 5. Coexistence Updates Required

1. `roles/wireguard_underlay/defaults/main.yml` — add `wg_allowed_extra_interfaces: []` (set to `['wg-rescue']` in `inventory/production/group_vars/wireguard_underlay.yml`).
2. `roles/wireguard_underlay/tasks/verify.yml` — update the 3 hygiene assertions (`/etc/wireguard` files, `wg show interfaces`, running `wg-quick@*` services) to reject anything outside `[wg_interface] + wg_allowed_extra_interfaces`.
3. `roles/ovn_ic/defaults/main.yml` — keep `51820` in `ovn_forbidden_ports` (and `51820–51823` forbidden in `wireguard_underlay`), preventing any OVN or `wg-ovn` collision with `wg-rescue`.

## 6. Android Tablet Setup (Zero-Secret Workflow)

1. Install the official FOSS **WireGuard** app (F-Droid or Google Play).
2. Create a new tunnel **from scratch** → tap the generate button to create the keypair on-device (private key never leaves the tablet).
3. Copy **only the Public Key** into `ansible/inventory/production/group_vars/wireguard_rescue.yml` under `wg_rescue_clients`.
4. Fill in the remaining fields in the app after Ansible runs:
   - **Interface → Addresses:** `10.255.0.100/24`
   - **Interface → MTU:** `1420` *(optional; leave DNS blank)*
   - **Peer → Public key:** `de-fsn1-hv-01`'s `wg_rescue_public_key`
   - **Peer → Endpoint:** `46.224.174.85:51820`
   - **Peer → AllowedIPs:** `10.255.0.0/24`
   - **Peer → Persistent keepalive:** `25`
5. Test SSH directly to `10.255.0.1` (`de-fsn1-hv-01`) and `10.255.0.2` (`co-axm1-hv-01`) — zero dependency on Caddy or OVN.

## 7. Open Questions

1. **Tablet peer name:** Placeholder is `tab-admin-01`. Rename to anything you prefer (e.g., `android-tab`, `galaxy-tab`, etc.) before applying.
2. **Hetzner Cloud Firewall / host firewall:** Confirm inbound **UDP `51820`** is permitted on `de-fsn1-hv-01` (both Hetzner Cloud Console firewall if enabled, and `nftables`/`ufw` if active).
3. **SSH restriction on `wg-rescue`:** Keep standard `sshd` listening on all interfaces (default, matches existing OOB) — or later restrict/add `AllowUsers` rules in a separate hardening task.
