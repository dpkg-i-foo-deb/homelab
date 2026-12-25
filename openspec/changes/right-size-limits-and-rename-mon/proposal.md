# Proposal: Right-Size Container CPU/RAM Limits, Audit `cloud-init`, and Rename `monitoring` Containers

## Why

Before deploying **Garage S3** and the zero-paywall observability stack (**Prometheus + Thanos + OpenTelemetry Collector + Perses**), a codebase audit (`./scripts/audit_tofu_limits.py`) revealed critical resource misallocations on **both** hypervisors and multiple `cloud-init` hygiene gaps:

1. **`de-fsn1-hv-01` (`vps-hetzner`, physical: `4 CPUs / 8 GiB RAM`) is overcommitted on RAM:**
   - **Assigned today: `15 vCPUs` (3.75×) and `9,144 MiB (8.93 GiB)` RAM** — **112% of physical RAM**, leaving zero guaranteed headroom for the hypervisor OS, OVS/OVN, WireGuard, Incus, or kernel page cache.
   - `remote` has no `limits.cpu.allowance` set (can burst all 2 cores unthrottled), while `monitoring` is starved at `512 MiB` / `20%`.
   - `vpn.tofu` and `reverse-proxy.tofu` are missing `/tmp` and `/var/tmp` `tmpfs:` mounts.
2. **`co-axm1-hv-01` (`cube-server`, physical: `12 CPUs / 96 GiB RAM`) leaves only `10 GiB` headroom:**
   - **Assigned today: `31 vCPUs` and `86.00 GiB` RAM** — massively overallocated on idle workloads (e.g., **24 GiB total** across 3 Blocky DNS containers; `16 GiB` on `registry`; `8 GiB` on `reverse-proxy`; `4 GiB` on `bastion` and `torrent`).
   - Meanwhile `monitoring` is starved at `1 CPU / 10% allowance / 2 GiB` — far too slow for Prometheus + Thanos + Perses + Gatus.
3. **Uncapped `tmpfs:` mounts bypass `limits.memory`:**
   - Per Incus documentation (`lxc/incus#1822`), data written to `source = "tmpfs:"` disk devices is **NOT counted toward `limits.memory`** unless capped with `size=`. Today **zero** `tmpfs:` mounts in either environment specify `size=`.
4. **Both `cloud-init/generic.yml.tftpl` templates are byte-for-byte identical and have 9 concrete issues** that should be fixed *before* provisioning new containers (`co-axm1-mon` / `de-fsn1-mon` will be the first containers built from the clean template).
5. **Naming compliance:** Both Incus monitoring instances are still named `monitoring` with underscore storage volumes (`monitoring_data`, `monitoring_metrics`, `monitoring_logs`) instead of canonical `<site>-<role>` (`co-axm1-mon`, `de-fsn1-mon`) per `openspec/specs/inventory-naming/spec.md`.

## What Changes

1. **Right-size CPU, `limits.cpu.allowance`, and RAM** across all 11 `co-axm1` containers and all 8 `de-fsn1` containers (leaving healthy hypervisor headroom on both hosts — ~25–30% RAM free on `de-fsn1` and ~40+ GiB free on `co-axm1`).
2. **Cap every `tmpfs:` disk device with explicit `size=`** (and add missing `/tmp` + `/var/tmp` `tmpfs:` mounts on `de-fsn1` `vpn.tofu` and `reverse-proxy.tofu`).
3. **Clean up both `cloud-init/generic.yml.tftpl` templates** (fixing `sshd_config.d` drop-in, `KbdInteractiveAuthentication no`, `systemd-container`, removing `telnet`, aligning `sudo`/`adm`/`systemd-journal` groups, and resolving password/timezone/apt-timer open questions).
4. **Destroy and recreate both `monitoring` containers** as **`co-axm1-mon`** (`10.0.7.10`) and **`de-fsn1-mon`** (`10.0.251.11`) with hyphenated storage volumes (`co-axm1-mon-{data,metrics,logs}`, `de-fsn1-mon-data`), making them the first containers to fully comply with the naming schema end-to-end (Incus instance + OS hostname + Ansible inventory + storage volumes).
5. **Update `README.md`** Mermaid diagrams and reference tables in the same change.

## Out of Scope

- Deploying Garage S3, Prometheus/Thanos, OTel Collector, or Perses (separate follow-up proposals once limits and `co-axm1-mon` / `de-fsn1-mon` are ready).
- Renaming the other 17 existing containers (only the two `monitoring` containers are destroyed/recreated here as the compliance pilot).
- Moving `/var/log/caddy` to `tmpfs:` or exposing Caddy `/metrics` (separate ROADMAP items).

## Impact

- **OpenTofu:** `infra/environments/cube-server/system-containers/*.tofu`, `infra/environments/vps-hetzner/default/system-containers/*.tofu`, both `cloud-init/generic.yml.tftpl`.
- **Downtime:** Brief container restart when updating `limits.memory`/`tmpfs:` devices; **full recreate** (data wipe unless backed up/migrated) for `monitoring` → `co-axm1-mon` and `de-fsn1-mon` (only Gatus config/history today — Gatus config is declarative in Ansible).
- **Risk:** Eliminating `de-fsn1` memory overcommit significantly **reduces** OOM-killer risk. Live RAM/CPU usage should be measured via `incus info` before applying aggressive reductions.
