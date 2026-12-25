# Design: Resource Limits, `cloud-init` Review & `monitoring` Rename

## 1. Verified Incus Semantics (from official docs: `linuxcontainers.org/incus/docs/main/reference/instance_options/`)

- **`limits.cpu` (`cpuset` controller)**:
  - Integer count (e.g., `2`) triggers **dynamic load-balancing across host cores** (rebalanced on every start/stop/hotplug) and scopes LXCFS `/proc/cpuinfo` & `nproc`. Range/list syntax (e.g., `"0-3"`) pins to specific physical cores.
  - Overcommitting integer counts across containers is safe; it only limits how many cores each container can spread threads across.
- **`limits.cpu.allowance` (`cpu` controller — TWO distinct modes)**:
  - **Percentage mode (e.g., `"50%"`) = SOFT limit (`cpu.weight` / shares)**: Applied **only under contention** to compute relative scheduler weight among instances sharing the same CPU(s). When the host is idle, a container with `"10%"` can still burst to a full core!
  - **Time-slice mode (e.g., `"25ms/100ms"`, `"100ms/100ms"`, `"200ms/100ms"`) = HARD limit (CFS quota / `cpu.max`)**: Relative to **one CPU worth of time** (`100ms/100ms` = 1 core max, `200ms/100ms` = 2 cores max).
  - **Official guidance:** *"if you use `limits.cpu.allowance` with a time limit, you should avoid using `limits.cpu` in addition, because that puts a lot of constraints on the scheduler and might lead to less efficient allocations."*
  - All containers in this repo currently use **percentage mode** (soft shares), which is ideal for bursty homelab workloads.
- **`limits.cpu.priority` (`cpu` controller, `0–10`, default `10` = max)**: Scheduler tie-breaker when containers sharing CPUs have equal `%` allowances. Currently unset everywhere (all equal at `10`).
- **Memory (`limits.memory`, `limits.memory.enforce`, `limits.memory.oom_priority`)**:
  - `limits.memory.enforce` defaults to **`hard`** (cgroup v2 `memory.max` — cannot exceed limit). `soft` allows bursting when host RAM is free.
  - `limits.memory.swap.priority` has **no effect on cgroup v2**.
  - `limits.memory.oom_priority` (`-1000` to `1000`, default `0`): negative values protect critical infrastructure (e.g., DNS, `reverse-proxy`, `bastion`) from the OOM killer.
- **`source = "tmpfs:"` memory accounting (`lxc/incus#1822`)**: Writes to a `tmpfs:` disk device are **NOT** counted toward `limits.memory`. Every `tmpfs:` mount therefore **must** carry an explicit `size=` cap so worst-case memory is bounded (`limits.memory + sum(tmpfs size)`).
- **Stopping before `tmpfs:` device changes**: Incus rejects adding/updating `tmpfs:` devices on running containers — stop targeted instances before `tofu apply -target=...`. The `lxc/incus` provider auto-starts them afterward.

## 2. Current vs Proposed Resource Allocation

### A. `de-fsn1-hv-01` (`vps-hetzner`) — Physical: **4 CPUs / 7.6 GiB usable RAM (`0B` swap)**

Live host usage: **`4.2 GiB used / 3.4 GiB available`**. Current configured total: **`15 vCPUs` | `8.93 GiB` (117% OVERCOMMIT!)**.

| Instance | Live `Memory (current)` | Current CPU / Allow / RAM | Proposed CPU / Allow / RAM | Rationale |
|---|---|---|---|---|
| `dns-hetzner` (`10.0.254.5`) | `257.43 MiB` | `2` / `50%` / `512 MiB` | `1` / `50%` / `512 MiB` | Blocky + HaGeZi `ultimate.txt` (~2.5M domains; reload spikes possible — keep 2× live) |
| `vpn` (`10.0.254.12`) | `265.95 MiB` | `2` / `10%` / `512 MiB` | `1` / `25%` / `512 MiB` | Headroom for future VPN replacement; add `/tmp` & `/var/tmp` `tmpfs:` |
| `knowledge` (`10.0.254.11`) | `365.56 MiB` | `2` / `50%` / `512 MiB` | `1` / `50%` / `512 MiB` | Trilium (Node.js) + oauth2-proxy |
| `reverse-proxy` (`10.0.253.10`) | `453.59 MiB` | `2` / `20%` / `1500 MiB` | `2` / `50%` / `768 MiB` | Caddy + Coraza WAF (+ collector later); add `/tmp` & `/var/tmp` `tmpfs:` |
| `security` (`10.0.254.10`) | `1.13 GiB` | `2` / `50%` / `1500 MiB` | `2` / `50%` / `1536 MiB` | Keycloak (JVM) + PostgreSQL 19 + Vaultwarden |
| `registry` (`10.0.254.13`) | `576.37 MiB` | `2` / `80%` / `2 GiB` | `2` / `50%` / `1024 MiB` | Zot + Trivy DB scan headroom |
| `remote` (`10.0.251.10`) | **`1.36 GiB`** | `2` / `unset` / `2 GiB` | `1` / `50%` / **`1536 MiB`** | Raised from `768 MiB` draft after live measurement to prevent OOM |
| `monitoring` → **`de-fsn1-mon`** (`10.0.255.10`) | `309.71 MiB` | `1` / `20%` / `512 MiB` | `1` / `50%` / `768 MiB` | Gatus + headroom for future Garage/collector agent (moved onto dedicated `de-fsn1` `monitoring` network) |
| *(disposable)* `ovn-test-de` | `109.26 MiB` | — | *(remove)* | Tracked separately on ROADMAP |
| **TOTAL (8 managed)** | **`~4.7 GiB` sum*** | **`15 vCPUs` \| `8.93 GiB`** | **`11 vCPUs` \| `7.00 GiB` (6,912–7,168 MiB)** | **Drops overcommit by `1.93 GiB`; leaves `~0.6–0.8 GiB` strict buffer** *(note: `incus info` includes reclaimable page cache; enabling ZRAM on `de-fsn1-hv-01` later will add extra safety)* |

> **Honest note on `de-fsn1` (`7.6 GiB` physical):** Because `remote` (`1.36 GiB`) and `security` (`1.13 GiB`) legitimately consume ~`2.5 GiB` on their own, lowering the hard sum to `6.25 GiB` without risking OOM isn't realistic right now. Setting **`7,168 MiB` (`7.00 GiB`)** — or `6,912 MiB` (`6.75 GiB`) if `de-fsn1-mon` stays at `512 MiB` until upgraded — eliminates the `8.93 GiB` overcommit safely while leaving real headroom.

### B. `co-axm1-hv-01` (`cube-server`) — Physical: **12 CPUs / 94 GiB usable RAM (`0B` swap)**

Live host usage: **`6.9 GiB used / 87 GiB available`**. Current configured total: **`31 vCPUs` | `86.00 GiB` (only `8–10 GiB` headroom)**.

| Instance | Live `Memory (current)` | Current CPU / Allow / RAM | Proposed CPU / Allow / RAM | Rationale |
|---|---|---|---|---|
| `dns-home` (`10.0.2.2`) | **`807.26 MiB`** | `2` / `50%` / `8 GiB` | `1` / `50%` / **`2 GiB`** | Blocky + HaGeZi `ultimate.txt` (~2.5M domains; reload spikes 3–4×); saves `6 GiB` |
| `dns-vpn` (`10.0.2.4`) | `465.76 MiB` | `2` / `50%` / `8 GiB` | `1` / `50%` / **`2 GiB`** | Same Blocky headroom; saves `6 GiB` |
| `dns-homelab` (`10.0.2.5`) | `450.29 MiB` | `2` / `50%` / `8 GiB` | `1` / `50%` / **`2 GiB`** | Same Blocky headroom; saves `6 GiB` |
| `bastion` (`10.0.1.10`) | `728.48 MiB` | `1` / `20%` / `4 GiB` | `2` / `50%` / `2 GiB` | OpenTofu + Ansible CLI bursts |
| `torrent` (`10.0.4.10`) | `287.62 MiB` | `1` / `10%` / `4 GiB` | `2` / `25%` / **`4 GiB`** | Kept `4 GiB` for future qBittorrent/libtorrent page cache |
| `reverse-proxy` (`10.0.5.10`) | `1016.86 MiB` | `2` / `50%` / `8 GiB` | `2` / `50%` / `2 GiB` | Caddy + Coraza WAF (+ collector) |
| `code` (`10.0.0.15`) | `1.77 GiB` | `4` / `80%` / `8 GiB` | `4` / `80%` / `6 GiB` | Interactive IDE + language servers |
| `streaming` (`10.0.0.13`) | **`7.02 GiB`** | `4` / `50%` / `8 GiB` | `4` / `75%` / **`12 GiB`** | Raised from `8 GiB` — Immich ML + Navidrome + page cache |
| `automation` (`10.0.1.11`) | `665.45 MiB` | `4` / `80%` / `12 GiB` | `4` / `80%` / `8 GiB` | Woodpecker CI + container image builds |
| `registry` (`10.0.0.14`) | **`7.46 GiB`** | `8` / `80%` / `16 GiB` | `4` / `80%` / **`10 GiB`** | Raised from `4 GiB` draft after live measurement (Zot + Trivy + blobs cache) |
| `monitoring` → **`co-axm1-mon`** (`10.0.7.10`) | `1.76 GiB` | `1` / `10%` / `2 GiB` | `4` / `75%` / **`8 GiB`** | Ready for Garage S3 + Prometheus + Thanos + OTel + Perses |
| *(disposable)* `ovn-test-co` | `254.71 MiB` | — | *(remove)* | Tracked separately on ROADMAP |
| **TOTAL (11 managed)** | **`~22.5 GiB` sum*** | **`31 vCPUs` \| `86.00 GiB`** | **`29 vCPUs` \| `58.00 GiB`** | **Leaves `36 GiB` (38%) free on `94 GiB` host (`51 GiB` less than old DNS/reg waste)** |

*`incus info` `Memory (current)` counts reclaimable Linux page cache inside each container cgroup, which is why the sum of container readings exceeds `free -h`'s `used` figure.*

### C. Explicit `tmpfs:` `size=` caps (both sites)
| Mount | `de-fsn1` cap | `co-axm1` cap |
|---|---|---|
| `/tmp` | `size=64MiB` (`128MiB` on `registry`/`security`) | `size=256MiB` (`512MiB` on `automation`/`registry`/`code`) |
| `/var/tmp` | `size=32MiB` | `size=128MiB` |
| `/var/log/journal` | `size=128MiB` (matches `SystemMaxUse=100M`) | `size=128MiB` (matches `SystemMaxUse=100M`) |

## 3. `cloud-init/generic.yml.tftpl` Audit (both sites are byte-for-byte identical)

| # | Finding | Severity | Proposed Fix |
|---|---|---|---|
| 1 | Overwrites entire `/etc/ssh/sshd_config` — removes Debian's `Include /etc/ssh/sshd_config.d/*.conf` | High | Write drop-in `/etc/ssh/sshd_config.d/99-homelab.conf` instead |
| 2 | `ChallengeResponseAuthentication no` (deprecated in OpenSSH 8.7+) | Medium | Replace with `KbdInteractiveAuthentication no` |
| 3 | Missing `systemd-container` in `packages:` | Medium | Add `systemd-container` so `machinectl shell bmc@` works on first boot |
| 4 | `telnet` in `packages:` | Low | Remove `telnet` (legacy/insecure); keep `curl`, add `netcat-openbsd` only if desired |
| 5 | `bmc` / `ansible` lack `sudo`, `adm`, `systemd-journal` in `groups:` | Low | Add `sudo, adm, systemd-journal` on first boot (keeps cloud-init aligned with `roles/base`) |
| 6 | `lock_passwd: false` on `ansible` while `ssh_pwauth: False` | Low | Keep `lock_passwd: false` for now (preserves `incus console` fallback); revisit in Ansible user hardening ROADMAP task |
| 7 | `timezone: America/Bogota` on `vps-hetzner` (Falkenstein DE) | Info | **Keep `America/Bogota`** (confirmed by user for debugging simplicity) |
| 8 | `runcmd` disables `apt-daily.timer` & `apt-daily-upgrade.timer` | **High** | **Remove those disables** and install/enable `unattended-upgrades` in `cloud-init` (confirmed by user for automated security patches) |
| 9 | Missing `hostname` / `manage_etc_hosts` note | Info | Incus sets hostname from `name` (`co-axm1-mon` / `de-fsn1-mon`); leave `manage_etc_hosts` off so Ansible owns `/etc/hosts` cleanly |

## 4. `monitoring` Network Requirement, Destroy & Rename Plan

**Security requirement:** A dedicated `monitoring` OVN network MUST exist on **both** sites so observability workloads receive distinct OVN ACLs from `management` (e.g., SSH port `22` allowed only from `management`, telemetry ingest allowed from workload subnets).

- **`co-axm1` (`cube-server`):** `monitoring` already exists at **`10.0.7.0/24`** (`co-axm1-mon` = `10.0.7.10`) — keep it as-is. Do **not** reuse retired `10.0.6.0/24` (in `ovn_ic_forbidden_route_prefixes`).
- **`de-fsn1` (`vps-hetzner`):** Create a new **`monitoring`** OVN network at **`10.0.255.0/24`** (`dns.nameservers = "10.0.254.5"`, `bridge.mtu = "1360"`, `ipv4.nat = true`, `ipv6.address = "none"`). Avoids retired `10.0.252.0/24` (in `ovn_ic_forbidden_route_prefixes`) and does **not** overlap `wg-rescue` (`10.255.0.0/24`).
  - Add `10.0.255.0/24` to `vps-hetzner/networks/ovn-uplink.tofu` `ipv4.routes`.
  - Add local peerings on `de-fsn1`: `monitoring ↔ dmz`, `monitoring ↔ management`, `monitoring ↔ trusted`.
  - Add remote `ovn-ic` peering: `co-axm1` `monitoring` ↔ `de-fsn1` `monitoring` (keep `monitoring-mgmt` so Termix on `de-fsn1` `management` still reaches `co-axm1-mon`, since OVN peerings are non-transitive).
  - Move `de-fsn1-mon` onto `monitoring` at **`10.0.255.10`** and update `ansible/inventory/production/hosts.yaml`.

| Site | Old Instance → New Instance | IP | Network | Old Volumes → New Volumes |
|---|---|---|---|---|
| `co-axm1` | `monitoring` → **`co-axm1-mon`** | `10.0.7.10` *(preserved)* | `monitoring` *(existing `10.0.7.0/24`)* | `monitoring_{data,metrics,logs}` → **`co-axm1-mon-{data,metrics,logs}`** |
| `de-fsn1` | `monitoring` → **`de-fsn1-mon`** | **`10.0.255.10`** *(moved from `10.0.251.11`)* | **`monitoring`** *(new `10.0.255.0/24`)* | `monitoring_data` → **`de-fsn1-mon-data`** |

**Zero-guess procedure:**
1. Verify nothing valuable lives on `monitoring_data` / `monitoring_metrics` / `monitoring_logs` on `co-axm1` or `monitoring_data` on `de-fsn1` (Gatus config is declarative in Ansible; Prometheus/Loki are being replaced).
2. Add `de-fsn1` `monitoring` OVN network (`10.0.255.0/24`), peerings, and `ovn-uplink` route; move `de-fsn1-mon` to `10.0.255.10`; update `hosts.yaml` and `README.md`.
3. Run `tofu plan` on bastion — confirm it **only** adds the new `de-fsn1` `monitoring` network/peerings, updates `monitoring` resource limits/`tmpfs:`, and destroys/recreates the two `monitoring` instances & volumes.
4. Run `tofu apply` on bastion (first containers created with the new `cloud-init/generic.yml.tftpl`!).
5. Run `ansible-playbook ansible/playbooks/base.yml --limit co-axm1-mon,de-fsn1-mon --ask-vault-pass --ask-become-pass` and `monitoring.yml` (never full `site.yml`!).

## 5. Decisions Resolved
1. **`ansible` `lock_passwd`:** Kept `false` for now (console fallback; full SSH/sudo hardening tracked separately on `ROADMAP.md`).
2. **`timezone` on `de-fsn1`:** Kept `America/Bogota` for operator debugging simplicity.
3. **`apt-daily.timer` / `apt-daily-upgrade.timer`:** **Enabled** (paired with `unattended-upgrades` package) so containers receive automated security updates for basic vulnerabilities.
