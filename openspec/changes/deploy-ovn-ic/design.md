# Design

## Context

See [proposal.md](proposal.md) for motivation. Observed repository state and prerequisites:

- **Underlay live**: `wg-ovn` (`10.250.0.0/24`, UDP `51830`, MTU `1420`) connects `de-fsn1-hv-01` (`10.250.0.1`) and `co-axm1-hv-01` (`10.250.0.2`).
- **Inventory naming**: Standardized in `ansible-inventory-migration` (`co-axm1-hv-01` / `de-fsn1-hv-01`, `site_co_axm1` / `site_de_fsn1`).
- **No local host firewall**: Ingress on `de-fsn1-hv-01` (`46.224.174.85`) is controlled solely by Hetzner Cloud Firewall, so `IC-NB` (`6645/tcp`) and `IC-SB` (`6646/tcp`) **must** explicitly bind `10.250.0.1` instead of `0.0.0.0`.
- **Rule #6 full untruncated port audit (`infra/`, `ansible/playbooks/`, `ansible/inventory/`)**:
  - Existing host-bound proxy ports on `de-fsn1-hv-01`: `80` (TCP/UDP), `443` (TCP/UDP), `51820–51823/udp`.
  - Existing host-bound underlay port on both hosts: `51830/udp` (`wg-ovn`).
  - Checked OVN/OVS ports (`6081/udp`, `6640`, `6641/tcp`, `6642/tcp`, `6645/tcp`, `6646/tcp`, `6632`, `4789`): **ZERO conflicts** across all non-vault config files.

```mermaid
flowchart LR
  subgraph AXM["Site co-axm1 (onprem)"]
    H1["co-axm1-hv-01<br/>wg-ovn: 10.250.0.2"]
    DB1["Local NB/SB DBs<br/>(unix sockets)"]
    IC1["ovn-ic daemon<br/>AZ: co-axm1"]
    H1 --- DB1
    H1 --- IC1
  end

  subgraph FSN["Site de-fsn1 (cloud)"]
    H2["de-fsn1-hv-01<br/>wg-ovn: 10.250.0.1"]
    DB2["Local NB/SB DBs<br/>(unix sockets)"]
    IC2["ovn-ic daemon<br/>AZ: de-fsn1"]
    ICDB["Global IC-NB :6645<br/>Global IC-SB :6646<br/>(bound to 10.250.0.1)"]
    H2 --- DB2
    H2 --- IC2
    H2 --- ICDB
  end

  IC1 <-->|"TCP 6645/6646 inside wg-ovn"| ICDB
  IC2 <-->|"TCP 6645/6646 inside wg-ovn"| ICDB
  H1 <-->|"Geneve UDP 6081 inside wg-ovn"| H2
```

## Goals / Non-Goals

**Goals:**
- Deploy autonomous per-site OVS/OVN stacks connected via OVN-IC strictly over `wg-ovn`.
- Guarantee zero public exposure of OVSDB or Geneve ports even without a local host firewall.
- Ensure clean reboot ordering (`wg-quick@wg-ovn.service` → `ovn-ic-db` → `ovn-ic`) and idempotent Ansible re-runs.
- Verify both AZs and gateway chassis register in `ovn-ic-sbctl show` before touching Incus.

**Non-Goals:**
- Configuring Incus (`incus config set network.ovn.*`, `incus_network_integration`, `type = "ovn"` networks, `incus_network_peer`) — scoped to the follow-up `add-parallel-ovn-networks` change.
- Creating manual Transit Switches yet (Incus Network Integrations manage Transit Switches and peer ports automatically when networks are peered in the next change).
- Deploying multi-node Raft OVSDB clustering (each site currently has 1 hypervisor; standalone local DBs can grow to Raft when a 3rd node arrives per site).
- Modifying `site.yml`, `.woodpecker/`, `infra/environments/`, or existing bridges.

## Decisions

### 1. Federated OVN-IC Architecture Over Single Stretched OVN
- **Decision**: Each site runs its own local `ovn-central` (NB/SB on Unix sockets) + `ovn-host` + `ovn-ic`; `de-fsn1-hv-01` additionally hosts the global `ovn-ic-db` (`IC-NB` / `IC-SB`).
- **Rationale**: Matches the two-remote Incus setup (`cube`, `hetzner-vps`), prevents WAN latency/drops from stalling local control planes, avoids 2-node Raft quorum problems, and directly maps to Incus's `network integration` model.
- **Alternative considered**: Single central OVN NB/SB shared across both sites. Rejected due to cross-WAN latency sensitivity and single-site control-plane blast radius.

### 2. Packages & Inventory Grouping
- Add two new functional role groups to `ansible/inventory/production/hosts.yaml`:
  - `ovn_ic_az`: `co-axm1-hv-01`, `de-fsn1-hv-01`
  - `ovn_ic_db`: `de-fsn1-hv-01`
- Packages installed via `ansible.builtin.apt`:
  - On `ovn_ic_az`: `openvswitch-switch`, `ovn-host`, `ovn-central`, `ovn-ic`
  - On `ovn_ic_db`: `ovn-ic-db`
- Per-host var `ovn_az_name`:
  - `co-axm1-hv-01/vars.yml`: `ovn_az_name: co-axm1`
  - `de-fsn1-hv-01/vars.yml`: `ovn_az_name: de-fsn1`
- Shared vars in `ansible/inventory/production/group_vars/ovn_ic_az.yml`:
  - `ovn_ic_db_host: de-fsn1-hv-01`
  - `ovn_ic_db_ip: 10.250.0.1`
  - `ovn_ic_nb_port: 6645`
  - `ovn_ic_sb_port: 6646`
  - `ovn_encap_type: geneve`
  - `ovn_encap_csum: true`
  - `ovn_remote: unix:/run/ovn/ovnsb_db.sock`
  - `ovn_target_logical_mtu: 1360` *(documented reference for next change: `1420 - 58 = 1362 → 1360`)*

### 3. Strict Underlay-Only Binding (Security Without Host Firewall)
- **Local NB/SB DBs**: Remain on local Unix sockets (`unix:/run/ovn/ovnnb_db.sock`, `unix:/run/ovn/ovnsb_db.sock`). No TCP listeners on `6641` or `6642`.
- **Global IC-NB / IC-SB DBs** (on `de-fsn1-hv-01`): Persist connections directly in the DBs bound strictly to `10.250.0.1`:
  ```bash
  ovn-ic-nbctl set-connection ptcp:6645:10.250.0.1
  ovn-ic-sbctl set-connection ptcp:6646:10.250.0.1
  ```
- **Why NOT `--db-ic-nb-create-insecure-remote=yes`?** That flag listens on `0.0.0.0:6645` / `0.0.0.0:6646`, exposing unauthenticated OVSDB sockets on the public IP if the Hetzner Cloud Firewall is ever misconfigured. Explicit `ptcp:<port>:10.250.0.1` eliminates that exposure at the socket level.
- **Role assertion**: Assert `ovn_ic_db_ip` is an RFC1918 address matching `hostvars[ovn_ic_db_host]['wg_address']` (never `0.0.0.0` or the public IP).
- **Geneve (`6081/udp`)**: Travels exclusively inside `wg-ovn` because `ovn-encap-ip` is `10.250.0.1` / `10.250.0.2`. Leave `6081`, `6645`, and `6646` closed on the Hetzner Cloud Firewall.
- *Future hardening note*: mTLS (`pssl:` / `ssl:`) can be layered later if additional untrusted hops ever enter the underlay, though WireGuard already authenticates and encrypts the transport layer end-to-end.

### 4. OVS `external_ids` & `NB_Global` Configuration
- OVS `open_vswitch . external_ids` (applied idempotently by reading current values or `ovs-vsctl set`):
  - `ovn-remote=unix:/run/ovn/ovnsb_db.sock`
  - `ovn-encap-type=geneve`
  - `ovn-encap-ip={{ wg_address.split('/')[0] }}`
  - `ovn-encap-csum=true`
  - `ovn-is-interconn=true`
  - `system-id={{ inventory_hostname }}` *(makes chassis entries readable as `co-axm1-hv-01` and `de-fsn1-hv-01` in `ovn-sbctl show` and `ovn-ic-sbctl show`!)*
- Local `NB_Global` (idempotent):
  - `name={{ ovn_az_name }}` (`co-axm1` / `de-fsn1`)
  - `options:ic-route-adv=true`
  - `options:ic-route-learn=true`
- **No static Transit Switch created here** (Incus manages them when peering networks in the next change).

### 5. Reboot-Safe Systemd Ordering & Daemon Options
- Write `/etc/default/ovn-ic` (or drop-in matching the installed Debian/Ubuntu unit — see Open Questions) passing:
  - `--ovn-ic-nb-db=tcp:10.250.0.1:6645`
  - `--ovn-ic-sb-db=tcp:10.250.0.1:6646`
  - `--ovn-northd-nb-db=unix:/run/ovn/ovnnb_db.sock`
  - `--ovn-northd-sb-db=unix:/run/ovn/ovnsb_db.sock`
- Add systemd drop-ins (`wait-wg-ovn.conf`) on `ovn-ic` (all AZs) and `ovn-ic-db` / `ovn-ovsdb-server-ic-*` (DB host):
  ```ini
  [Unit]
  After=network-online.target wg-quick@wg-ovn.service ovn-central.service
  Wants=wg-quick@wg-ovn.service

  [Service]
  Restart=on-failure
  RestartSec=5s
  ```
- **Why this matters**: If `de-fsn1-hv-01` reboots, `ovn-ic-db` cannot bind `10.250.0.1:6645` until `wg-quick@wg-ovn.service` creates `wg-ovn` and assigns `10.250.0.1`. Waiting on `wg-quick@wg-ovn.service` plus `Restart=on-failure` prevents boot-time race failures.

## Risks / Trade-offs

- **[Risk] `ovn-ic-db` on `de-fsn1-hv-01` is a single control-plane coordinator for cross-AZ route sync** → Mitigation: If `de-fsn1-hv-01` is down, both sites keep forwarding existing cached flows and `co-axm1` continues local OVN operations autonomously; a future 3rd node can turn `IC-NB`/`IC-SB` into a Raft cluster.
- **[Risk] Changing `system-id` on an existing OVS install** → Mitigation: Only set `external_ids:system-id={{ inventory_hostname }}` when `ovn-host` is fresh (or verify no existing Incus OVN chassis depends on the old UUID). Currently neither host uses OVN yet.
- **[Risk] `ptcp:6645:10.250.0.1` fails to bind if `wg-ovn` restarts** → Mitigation: Systemd `After=`/`Wants=wg-quick@wg-ovn.service` and `Restart=on-failure` (`RestartSec=5s`).
- **[Risk] Debian/Ubuntu package unit differences between Debian Trixie and Ubuntu Noble** → Mitigation: Track exact unit/env-file verification in Open Questions and inspect `systemctl cat ovn-ic ovn-ic-db` before/during live apply.
- **[Risk] Nested Geneve-over-WireGuard offloading glitches (GRO)** → Mitigation: Keep defaults during control-plane bring-up; verify data-plane throughput and `ethtool -K wg-ovn gro off` fallback during `add-parallel-ovn-networks`.

## Migration Plan

1. Confirm `ansible-inventory-migration` is complete (including `vault_wg_preshared_keys` check if PSKs exist) and `wg-ovn` passes `ping -M do -s 1392 10.250.0.1`.
2. Add `ovn_ic_az` / `ovn_ic_db` groups, vars, `dpkg_i_foo_deb.homelab.ovn_ic` role, and standalone `ansible/playbooks/ovn_ic.yml`.
3. Validate locally with `ansible-inventory`, `ansible-playbook --syntax-check`, and `ansible-lint` (`profile: production`, `strict: true`).
4. Run `--check --diff` against `de-fsn1-hv-01` and `co-axm1-hv-01`, then apply `ovn_ic.yml`.
5. Verify on both hosts:
   - `ss -tlnp | grep -E '664[1256]'` (on `de-fsn1-hv-01`: `6645` and `6646` bound **only** to `10.250.0.1`)
   - `ovs-vsctl get Open_vSwitch . external_ids`
   - `ovn-nbctl list NB_Global` (unique `name`, `ic-route-adv=true`, `ic-route-learn=true`)
   - `ovn-ic-sbctl show` (both AZs `co-axm1` and `de-fsn1` and both gateway chassis `co-axm1-hv-01` / `de-fsn1-hv-01` visible!)
6. **Rollback**: Stop/disable `ovn-ic`, `ovn-ic-db` (on hub), `ovn-central`, and `ovn-host`; remove drop-ins and `/etc/default/ovn-ic`. Zero effect on Incus, existing bridges, `vpn-gateway`, or `wg-ovn`.

## Open Questions

- **Exact OS version & systemd unit names on `co-axm1-hv-01` / `de-fsn1-hv-01`**: Confirm whether `ovn-ic` reads `OVN_CTL_OPTS` from `/etc/default/ovn-ic` or `/etc/default/ovn-central`, and the exact unit names shipped by `ovn-ic-db` (`ovn-ic-db.service` vs `ovn-ovsdb-server-ic-nb.service` / `ovn-ovsdb-server-ic-sb.service`) before finalizing the drop-in paths during apply.
