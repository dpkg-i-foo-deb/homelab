# Proposal

## Why

On `de-fsn1` (`vps-hetzner`), the public reverse-proxy edge network is already named **`dmz`** (`10.0.253.0/24`). On `co-axm1` (`cube-server`), the equivalent network is still named **`reverse_proxy`** (`10.0.5.0/24`). Because the two network names differ:

- Operators have inconsistent naming across sites (`reverse_proxy` vs. `dmz`).
- The cross-site peering between `co-axm1` and `de-fsn1` edge proxies cannot use the standard `ovn-ic` integration (which matches transit switches by network name); instead, it requires a custom `edge-proxy` peering on the `ovn-ic-peer` integration.

Renaming `co-axm1`'s `reverse_proxy` network to `dmz` aligns both sites with the naming scheme and moves the cross-site edge peering onto the standard `ovn-ic` integration (`dmz` ↔ `dmz`).

## What Changes

- **Rename `co-axm1` OVN network `reverse_proxy` → `dmz`** in `infra/environments/cube-server/`, keeping the existing subnet (`10.0.5.1/24`), container IP (`10.0.5.10`), and inner forward IP (`10.240.0.242`) unchanged so Ansible inventory, Blocky split-horizon DNS, Caddy configs, Prometheus scrapes, and `ovn-uplink`'s `ipv4.routes` require **zero renumbering**.
- **Simplify cross-site edge peering onto standard `ovn-ic`:**
  - Replace `edge-proxy` (`ovn-ic-peer` integration) on both `co-axm1` (`reverse_proxy_edge_remote`) and `de-fsn1` (`dmz_edge_remote`) with matching-name `ovn-ic` peers (`name = "ovn-ic-peer"`, `target_integration = incus_network_integration.ovn_ic.name`), matching `trusted`, `management`, and `ovn-smoke`.
  - Keep `incus_network_integration.ovn_ic_peer` itself intact because `dns-mgmt`, `monitoring-mgmt`, `torrent-mgmt`, and `untrusted-mgmt` still depend on it.
- **Update local peerings & inner forward on `co-axm1`:**
  - Update all 3 bidirectional local peering pairs (`management`, `monitoring`, `dns`, plus `trusted` — 4 pairs / 8 `incus_network_peer` resources) from `reverse_proxy` / `reverse-proxy-peer` to `dmz` / `dmz-peer`.
  - Move `incus_network_forward.reverse_proxy_lan` (`10.240.0.242:80/443` → `10.0.5.10`) to `incus_network_forward.dmz_lan` on `dmz`, updating `incus_network_forward.ovn_uplink_dns_home`'s `depends_on` **without** recreating the outer `192.168.8.10` forward (so home LAN DNS on port `53` stays online throughout).
- **Reattach `co-axm1-proxy` (`reverse-proxy`) cleanly:** move `eth0` from `reverse_proxy` to `dmz` with static IP `10.0.5.10` (zero container reinstall; `reverse-proxy` instance name, storage volume `reverse_proxy_data`, and Ansible group `reverse_proxy_servers` stay unchanged).
- **Update living documentation (`README.md`)** in the same change per `AGENTS.md` (Mermaid diagrams 1–3 and reference tables).

### Out of Scope

- Renaming the **`reverse-proxy` container instance**, storage volume (`reverse_proxy_data`), Ansible group (`reverse_proxy_servers`), playbook (`reverse_proxy.yml`), or `blocky_reverse_proxy_target` variable — this change renames the **network** only.
- Renumbering `10.0.5.0/24` or changing `10.240.0.242` / `10.0.5.10` (subnet cleanup is tracked separately in `openspec/ROADMAP.md`).
- Retiring the `ovn-ic-peer` integration (still required by `dns-mgmt`, `monitoring-mgmt`, `torrent-mgmt`, and `untrusted-mgmt`).
- Changing `co-axm1` or `de-fsn1` hypervisor out-of-band access, `wg-ovn`, or `de-fsn1` `dmz` subnet (`10.0.253.0/24`).
- Modifying Ansible playbooks or deploying live changes during this planning proposal.

## Capabilities

### New Capabilities
- `co-axm1-dmz-network`: Defines the `co-axm1` `dmz` network naming standard, subnet/IP preservation (`10.0.5.0/24`), standard `ovn-ic` peering (`dmz` ↔ `dmz`), local peering updates, zero-reinstall container cutover, and `README.md` sync.

### Modified Capabilities
- `co-axm1-lan-ingress`: Updates references for the inner `10.240.0.242` forward from `reverse_proxy` / `incus_network_forward.reverse_proxy_lan` to `dmz` / `incus_network_forward.dmz_lan` (ports, IPs, and split-horizon DNS behavior remain identical).

## Impact

- **OpenTofu files (during apply):**
  - `infra/environments/cube-server/networks/dmz.tofu` (replacing `reverse-proxy.tofu`)
  - `infra/environments/cube-server/networks/outputs.tofu`
  - `infra/environments/cube-server/system-containers/variables.tofu`
  - `infra/environments/cube-server/system-containers/reverse-proxy.tofu`
  - `infra/environments/cube-server/system-containers.tofu`
  - `infra/environments/cube-server/ovn.tofu`
  - `infra/environments/vps-hetzner/ovn.tofu` (replacing `dmz_edge_remote` with `dmz_remote` on `ovn_ic`)
- **Documentation (during apply):** `README.md` (diagrams 1, 2, 3 and reference tables).
- **Downtime / Blast Radius:** Brief planned interruption (~30–60s) strictly on `co-axm1-proxy` (`reverse-proxy`, home LAN Caddy) while its `eth0` moves from `reverse_proxy` to `dmz` and the inner forward moves. Home LAN DNS (`192.168.8.10:53`), `co-axm1-hv-01` OOB SSH, `de-fsn1` public Caddy (`46.224.174.85`), and all other containers remain unaffected.
- **No Ansible changes required** because `10.0.5.10`, `192.168.8.10`, and all hostnames/group names are unchanged.
