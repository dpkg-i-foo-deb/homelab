# Design

## Context

See [proposal.md](proposal.md) for motivation. Verified prerequisites and constraints:

- **`wg-ovn` underlay live**: `10.250.0.1` (`de-fsn1-hv-01`) ↔ `10.250.0.2` (`co-axm1-hv-01`), UDP `51830`, MTU `1420` (unfragmented `ping -M do -s 1392` verified).
- **OVN-IC fabric live**: Both AZs (`co-axm1`, `de-fsn1`) registered in `ovn-ic-sbctl show`; `IC-NB` (`6645/tcp`) and `IC-SB` (`6646/tcp`) bound strictly to `10.250.0.1`; local `NB`/`SB` on Unix sockets; `ic-route-adv=true` / `ic-route-learn=true`.
- **OpenTofu provider pinned**: `lxc/incus` **`version = "1.0.2"`** in both `infra/environments/cube-server/providers.tofu` and `infra/environments/vps-hetzner/providers.tofu` (bundles `github.com/lxc/incus/v6` `v6.21.0`).
- **State location**: Lives on the bastion host (`co-axm1-bastion`), not on `code-server`. Only `tofu validate` runs locally; `tofu plan` / `tofu apply` run on the bastion.
- **Dirty unrelated file**: `infra/environments/vps-hetzner/default/system-containers/reverse-proxy.tofu` has an unrelated local modification — do **not** touch it.

## Goals / Non-Goals

**Goals:**
- Connect both Incus deployments to local OVN and global OVN-IC declaratively using `lxc/incus` `1.0.2` resources.
- Isolate every new resource completely from production bridges (`management`, `trusted`, etc.) and running containers.
- Catch every known Incus + OVN-IC quirk up front (explicit `bridge.mtu`, dedicated uplink `ipv4.ovn.ranges`, matching transit-switch name pattern, silent-failure checks).
- Prove end-to-end cross-site container connectivity with a disposable smoke-test container pair.

**Non-Goals:**
- Connecting or migrating `management`, `trusted`, `dns`, `monitoring`, `reverse-proxy`, `dmz`, `transit`, `torrent`, or `untrusted`.
- Modifying any existing container NIC or ACL resource.
- Setting up OVN-IC TLS (`pssl:`/`ssl:`) on top of WireGuard (WireGuard already encrypts and authenticates `10.250.0.0/24`).
- Multi-node Incus clustering or HA virtual router failover (single hypervisor per site today).

## Decisions

### 1. OpenTofu Resources Verified Against `lxc/incus` `v1.0.2`
All four required resources are supported natively in `lxc/incus` `v1.0.2`:

- **Local OVN northbound socket (no `incus_server` resource needed)**: Incus defaults `network.ovn.northbound_connection` to `"unix:/run/ovn/ovnnb_db.sock"` when unset. Declaring that default value via `incus_server` in `lxc/incus` `v1.0.2` fails at apply time (`element "network.ovn.northbound_connection" has vanished`) because Incus omits default-valued keys from its API response. Leaving it unset uses the local Unix socket cleanly without hitting the provider bug.
- **`incus_network_integration`** — Global integration pointing strictly to `10.250.0.1` over `wg-ovn`:
  ```hcl
  resource "incus_network_integration" "ovn_ic" {
    name        = "ovn-ic"
    type        = "ovn"
    description = "Multi-region OVN-IC fabric over wg-ovn"

    config = {
      "ovn.northbound_connection" = "tcp:10.250.0.1:6645"
      "ovn.southbound_connection" = "tcp:10.250.0.1:6646"
    }
  }
  ```
- **`incus_network`** — Dedicated parallel uplink (`type = "bridge"`) and isolated smoke-test overlay (`type = "ovn"`).
- **`incus_network_peer`** — Remote peering linking `ovn-smoke` to `ovn-ic`:
  ```hcl
  resource "incus_network_peer" "ovn_smoke_remote" {
    name               = "ovn-ic-peer"
    network            = incus_network.ovn_smoke.name
    type               = "remote"
    target_integration = incus_network_integration.ovn_ic.name
    description        = "Remote OVN-IC peering across co-axm1 and de-fsn1"
  }
  ```

### 2. Non-Overlapping Address Plan (Parallel to All Existing Bridges)

| Site | Network | Type | Subnet | Notes |
| :--- | :--- | :--- | :--- | :--- |
| `co-axm1` | `ovn-uplink` | `bridge` | `10.240.0.1/24` | `ipv4.nat = true`, `ipv4.dhcp = false`, `ipv4.ovn.ranges = "10.240.0.10-10.240.0.250"`, `ipv6.address = "none"` |
| `de-fsn1` | `ovn-uplink` | `bridge` | `10.241.0.1/24` | `ipv4.nat = true`, `ipv4.dhcp = false`, `ipv4.ovn.ranges = "10.241.0.10-10.241.0.250"`, `ipv6.address = "none"` |
| `co-axm1` | `ovn-smoke` | `ovn` | `10.242.1.1/24` | `network = ovn-uplink`, `bridge.mtu = "1360"`, `ipv6.address = "none"` |
| `de-fsn1` | `ovn-smoke` | `ovn` | `10.242.2.1/24` | `network = ovn-uplink`, `bridge.mtu = "1360"`, `ipv6.address = "none"` |

Zero overlap with `cube-server` (`10.0.0–8.0/24`, `192.168.8.0/24`), `wg-ovn` (`10.250.0.0/24`), or `vps-hetzner` (`10.0.251–254.0/24`).

### 3. Documented Incus + OVN-IC Quirks Handled by Design
- **Quirk 1 — `bridge.mtu` default is `1442`**: Incus assumes a `1500`-byte physical underlay and defaults `type = "ovn"` networks to `bridge.mtu = 1442`. Over `wg-ovn` (`1420`), `1442` would exceed the tunnel after Geneve encapsulation (`~58B`) and silently drop large packets. Both `ovn-smoke` networks explicitly set **`"bridge.mtu" = "1360"`** (`1420 - 58 = 1362 → 1360`).
- **Quirk 2 — Every OVN network requires an uplink parent with `ipv4.ovn.ranges` (and DHCPv4 disabled or non-overlapping `ipv4.dhcp.ranges`)**: Incus rejects `ipv4.ovn.ranges` when `ipv4.dhcp` is left at its `true` default without a non-overlapping `ipv4.dhcp.ranges`. Setting `"ipv4.dhcp" = false` on the dedicated `ovn-uplink` bridge avoids running dnsmasq where only OVN logical routers attach and reserves `241` router IPs per site (`10–250`).
- **Quirk 3 — Transit Switch name matching (`ovn.transit.pattern`)**: Default Incus template is `ts-incus-{{ integrationName }}-{{ projectName }}-{{ networkName }}`. Keeping `integration = "ovn-ic"`, `project = "default"`, and `network = "ovn-smoke"` identical on both sites automatically aligns both sites on **`ts-incus-ovn-ic-default-ovn-smoke`** with zero custom Pongo2 templates needed.
- **Quirk 4 — Silent OVN creation failure**: `incus network create --type=ovn` can report success even if OVN fails to bind a datapath or Transit Switch port. Verification **must** inspect `ovn-ic-nbctl show`, `ovn-nbctl show`, and actual ping/MTU traffic between disposable containers—never trust `tofu apply` exit code alone.
- **Quirk 5 — `incus_server` strips default-valued keys**: Avoid setting `network.ovn.northbound_connection = "unix:/run/ovn/ovnnb_db.sock"` in `incus_server` on `lxc/incus` `v1.0.2`; Incus omits built-in defaults from API responses, triggering a provider inconsistent-result error.
- **Quirk 6 — Non-NATed OVN subnets must be listed in uplink `ipv4.routes`**: When an OVN network runs with `ipv4.nat = false` (required for clean cross-site source-IP preservation), Incus rejects creation unless the parent `ovn-uplink` bridge declares that subnet in `"ipv4.routes"` (`10.242.1.0/24` on `co-axm1`, `10.242.2.0/24` on `de-fsn1`).

### 4. File Placement Matching Repository Layout
- `infra/environments/cube-server/ovn.tofu` & `infra/environments/vps-hetzner/ovn.tofu` — `incus_server.ovn`, `incus_network_integration.ovn_ic`, `incus_network.ovn_smoke`, `incus_network_peer.ovn_smoke_remote` (keeps OVN resources cleanly grouped and isolated from existing `networks/` modules!).
- `infra/environments/cube-server/networks/ovn-uplink.tofu` & `infra/environments/vps-hetzner/networks/ovn-uplink.tofu` (+ outputs in `networks/outputs.tofu`) — dedicated parallel uplink bridges.

*Alternative considered*: Putting `ovn-smoke` inside `networks/`. Keeping `ovn-smoke` and `incus_network_peer` in top-level `ovn.tofu` avoids passing `incus_network_integration` through extra module variable plumbing while keeping `networks/ovn-uplink.tofu` cleanly exported from `module.networks`.

## Risks / Trade-offs

- **[Risk] `tofu plan` / `apply` cannot run from `code-server`** → Mitigation: Run `tofu validate` locally (using `-backend=false` / `init -backend=false` if needed), then run `tofu plan` and `tofu apply` on `co-axm1-bastion`.
- **[Risk] `incus_server` resource may show `create` on first apply and `destroy` only unsets keys** → Mitigation: Expected behavior documented in `lxc/incus` provider docs; inspect `tofu plan` carefully to confirm only `network.ovn.northbound_connection` is listed.
- **[Risk] Nested Geneve-over-WireGuard offloading (GRO) drops bulk TCP packets** → Mitigation: Verify both ICMP DF (`ping -M do -s 1332` for `1360` MTU) and a quick TCP check between disposable containers; toggle `sudo ethtool -K wg-ovn gro off` on both hypervisors if drops appear.
- **[Risk] Future multi-hypervisor clustering per site** → Mitigation: Noted for later; today each site has 1 hypervisor, so a local `ovn-uplink` bridge is safe and simple. Multi-host clusters later will move `ovn-uplink` to a shared L2/VLAN interface.
- **[Risk] Uncommitted unrelated edit in `reverse-proxy.tofu`** → Mitigation: Do not touch `infra/environments/vps-hetzner/default/system-containers/reverse-proxy.tofu`.

## Migration Plan

1. Author `networks/ovn-uplink.tofu` (+ output) and `ovn.tofu` in both `infra/environments/cube-server/` and `infra/environments/vps-hetzner/`.
2. Validate syntax and schema locally with `tofu -chdir=infra/environments/<env> validate`.
3. On `co-axm1-bastion`, pull `feat/ovn-ic`, run `tofu init` / `tofu plan`, confirm zero changes to any existing network/instance, and apply `vps-hetzner` then `cube-server` (order doesn't break anything since `ovn-ic-db` is already up on `10.250.0.1`).
4. Verify `ovn-ic-nbctl --db=tcp:10.250.0.1:6645 show` displays `ts-incus-ovn-ic-default-ovn-smoke`, `incus network peer list ovn-smoke` shows both peers active, and `ovn-nbctl lr-route-list` shows the remote subnet learned automatically!
5. Spin up two disposable Debian containers (one per site attached to `ovn-smoke`), verify DHCP lease, MTU (`ip link show eth0` shows `1360`), cross-site ping, and `ping -M do -s 1332`, then delete the disposable containers.
6. **Rollback**: Remove `ovn.tofu` and `networks/ovn-uplink.tofu` and run `tofu apply` on the bastion (safely unsets `network.ovn.northbound_connection` and removes `ovn-smoke` / `ovn-uplink`). Zero impact on existing bridges or workloads.
