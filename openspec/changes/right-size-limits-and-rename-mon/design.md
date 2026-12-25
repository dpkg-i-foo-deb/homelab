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

### A. `de-fsn1-hv-01` (`vps-hetzner`) — Physical: **4 CPUs / 8 GiB RAM**

Current total (from `./scripts/audit_tofu_limits.py`): **`15 vCPUs` | `9,144 MiB (8.93 GiB)` — 112% OVERCOMMIT!**

| Instance | Current CPU / Allow / RAM | Proposed CPU / Allow / RAM | Rationale |
|---|---|---|---|
| `dns-hetzner` (`10.0.254.5`) | `2` / `50%` / `512 MiB` | `1` / `50%` / `384 MiB` | Blocky Go binary (~100–200 MiB RSS + lists) |
| `vpn` (`10.0.254.12`) | `2` / `10%` / `512 MiB` | `1` / `25%` / `384 MiB` | Headscale Go binary (~50–120 MiB); add `/tmp` & `/var/tmp` `tmpfs:` |
| `knowledge` (`10.0.254.11`) | `2` / `50%` / `512 MiB` | `1` / `50%` / `512 MiB` | Trilium (Node.js) + oauth2-proxy |
| `reverse-proxy` (`10.0.253.10`) | `2` / `20%` / `1500 MiB` | `2` / `50%` / `768 MiB` | Caddy + Coraza WAF (+ Promtail later); add `/tmp` & `/var/tmp` `tmpfs:` |
| `security` (`10.0.254.10`) | `2` / `50%` / `1500 MiB` | `2` / `50%` / `1536 MiB` | **Keycloak (JVM) + PostgreSQL 19 + Vaultwarden** — needs steady RAM |
| `registry` (`10.0.254.13`) | `2` / `80%` / `2 GiB` | `2` / `50%` / `1024 MiB` | Zot + Trivy DB scan spikes; verify live peak via `incus info` before lowering |
| `remote` (`10.0.251.10`) | `2` / `unset` / `2 GiB` | `1` / `50%` / `768 MiB` | Termix (Node.js/SSH gateway); set explicit allowance |
| `monitoring` → **`de-fsn1-mon`** (`10.0.251.11`) | `1` / `20%` / `512 MiB` | `1` / `50%` / `1024 MiB` | Gatus today + ready for Garage/OTel Collector/agent later |
| **TOTAL** | **`15 vCPUs` \| `8.93 GiB`** | **`11 vCPUs` \| `6.25 GiB`** | **Leaves `1.75 GiB` (22%) for hypervisor OS, OVS/OVN, WireGuard, page cache** |

> **Pre-apply gate (`tasks.md` 0.1):** Run `incus info` / `free -m` on `de-fsn1-hv-01` to verify **actual** peak RSS of `registry` (Trivy scans), `security` (JVM+Postgres), `remote`, and `reverse-proxy` before applying any reduction!

### B. `co-axm1-hv-01` (`cube-server`) — Physical: **12 CPUs / 96 GiB RAM**

Current total (from `./scripts/audit_tofu_limits.py`): **`31 vCPUs` | `86.00 GiB` — only `10 GiB` headroom!**

| Instance | Current CPU / Allow / RAM | Proposed CPU / Allow / RAM | Rationale |
|---|---|---|---|
| `dns-home` (`10.0.2.2`) | `2` / `50%` / `8 GiB` | `1` / `50%` / `1 GiB` | Blocky Go binary (~150 MiB); saves `7 GiB` |
| `dns-vpn` (`10.0.2.4`) | `2` / `50%` / `8 GiB` | `1` / `50%` / `1 GiB` | Blocky Go binary (~150 MiB); saves `7 GiB` |
| `dns-homelab` (`10.0.2.5`) | `2` / `50%` / `8 GiB` | `1` / `50%` / `1 GiB` | Blocky Go binary (~150 MiB); saves `7 GiB` |
| `bastion` (`10.0.1.10`) | `1` / `20%` / `4 GiB` | `2` / `50%` / `2 GiB` | OpenTofu + Ansible CLI bursts |
| `torrent` (`10.0.4.10`) | `1` / `10%` / `4 GiB` | `2` / `25%` / `2 GiB` | qBittorrent |
| `reverse-proxy` (`10.0.5.10`) | `2` / `50%` / `8 GiB` | `2` / `50%` / `2 GiB` | Caddy + Coraza WAF (+ Promtail/OTel) |
| `code` (`10.0.0.15`) | `4` / `80%` / `8 GiB` | `4` / `80%` / `8 GiB` | Interactive IDE + language servers |
| `streaming` (`10.0.0.13`) | `4` / `50%` / `8 GiB` | `4` / `75%` / `8 GiB` | **Immich (ML/transcoding) + Navidrome** |
| `automation` (`10.0.1.11`) | `4` / `80%` / `12 GiB` | `4` / `80%` / `8 GiB` | Woodpecker CI + container image builds |
| `registry` (`10.0.0.14`) | `8` / `80%` / `16 GiB` | `4` / `80%` / `4 GiB` | Zot + Trivy DB scan; saves `12 GiB` |
| `monitoring` → **`co-axm1-mon`** (`10.0.7.10`) | `1` / `10%` / `2 GiB` | `4` / `75%` / `8 GiB` | **Future Garage S3 + Prometheus + Thanos + logs/traces + Perses** |
| **TOTAL** | **`31 vCPUs` \| `86.00 GiB`** | **`27 vCPUs` \| `45.00 GiB`** | **Leaves `51 GiB` (53%) headroom for host OS, OVN, page cache & future services** |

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

## 4. `monitoring` Destroy & Rename Plan

No other `.tofu` file references the Incus instance name `monitoring` (only `ovn.tofu` references network `monitoring`, which stays unchanged).

| Site | Old Instance → New Instance | IP (preserved) | Network (preserved) | Old Volumes → New Volumes |
|---|---|---|---|---|
| `co-axm1` | `monitoring` → **`co-axm1-mon`** | `10.0.7.10` | `monitoring` | `monitoring_{data,metrics,logs}` → **`co-axm1-mon-{data,metrics,logs}`** |
| `de-fsn1` | `monitoring` → **`de-fsn1-mon`** | `10.0.251.11` | `management` | `monitoring_data` → **`de-fsn1-mon-data`** |

**Zero-guess procedure:**
1. Verify nothing valuable lives on `monitoring_data` / `monitoring_metrics` / `monitoring_logs` on `co-axm1` or `monitoring_data` on `de-fsn1` (Gatus config is declarative in Ansible; Prometheus/Loki are being replaced).
2. Update both `monitoring.tofu` files (resource labels, `name =`, volume names, `lxc_username_description`, new limits, `tmpfs:` `size=`).
3. Run `tofu plan` on bastion — confirm it **only** destroys old `monitoring` + old volumes and creates `co-axm1-mon` / `de-fsn1-mon` + new volumes (zero impact to networks/peers!).
4. Run `tofu apply` on bastion (first containers created with the new `cloud-init/generic.yml.tftpl`!).
5. Run `ansible-playbook ansible/playbooks/base.yml --limit co-axm1-mon,de-fsn1-mon --ask-vault-pass --ask-become-pass` and `monitoring.yml` (never full `site.yml`!).

## 5. Decisions Resolved
1. **`ansible` `lock_passwd`:** Kept `false` for now (console fallback; full SSH/sudo hardening tracked separately on `ROADMAP.md`).
2. **`timezone` on `de-fsn1`:** Kept `America/Bogota` for operator debugging simplicity.
3. **`apt-daily.timer` / `apt-daily-upgrade.timer`:** **Enabled** (paired with `unattended-upgrades` package) so containers receive automated security updates for basic vulnerabilities.
