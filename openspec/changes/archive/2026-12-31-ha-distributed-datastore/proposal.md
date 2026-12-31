# Proposal: HA Distributed Datastore (`data` Tier — Garage + PostgreSQL 19)

## Why

Application databases and object storage are currently fragmented or single-node (`postgres` inside `de-fsn1-sec`, Immich Postgres inside `co-axm1-media`, no distributed S3 backend for Thanos/logs/backups). To enable multi-site HA for stateless/DB-backed apps and unlock the zero-paywall observability stack (**Garage → Prometheus + Thanos + OTel + Perses**), the homelab needs a dedicated, isolated **`data`** tier across `co-axm1` and `de-fsn1`.

## What Changes

- **New dedicated `data` OVN network on both sites** (enterprise 3-tier segmentation, matching our `monitoring` pattern):
  - `co-axm1`: `data` = **`10.0.3.0/24`** (empty slot between `dns` `10.0.2.0/24` and `torrent` `10.0.4.0/24`).
  - `de-fsn1`: `data` = **`10.0.250.0/24`** (right before `management` `10.0.251.0/24`; avoids retired `10.0.252.0/24`, `wg-ovn` `10.250.0.0/24`, and `wg-rescue` `10.255.0.0/24`).
  - Cross-site peering via standard `ovn-ic: data`, plus local peerings to `trusted`, `management`, and `monitoring` (and `dns` on `co-axm1`).
  - Prepared for strict default-deny OVN ACLs (app ports from authorized subnets only; replication strictly intra-`data`; SSH `22` only from `management`).
- **Two dedicated datastore system containers (canonical naming schema, backed by `virt-main` on both sites):**
  - **`co-axm1-db-01`** (`10.0.3.10`, `2 CPUs / 60% / 4 GiB`, `virt-main` volumes `co-axm1-db-01-{pg,garage}`).
  - **`de-fsn1-db-01`** (`10.0.250.10`, `1 CPU / 50% / 1 GiB`, `virt-main` volumes `de-fsn1-db-01-{pg,garage}` — offset by migrating Postgres out of `de-fsn1-sec` so `de-fsn1-sec` drops from `1536 MiB` → `1024 MiB`).
- **100% FOSS, zero-paywall, Podman Quadlet datastore stack (no Kubernetes, no Docker, no CockroachDB BSL, no MongoDB SSPL, no MinIO stripped community):**
  - **Garage (AGPL-3.0):** Distributed S3-compatible object storage across both sites (`rf=2` in Phase 1; `rf=3` with optional 3rd witness in Phase 2).
  - **PostgreSQL 19 (PostgreSQL License):** Primary on `de-fsn1-db-01` (lowest latency for Keycloak/Vaultwarden/Trilium) + async streaming replica on `co-axm1-db-01` + **pgBackRest (MIT)** continuous WAL archiving & backups to Garage S3. Use `JSONB` + GIN if document storage is ever needed (or **FerretDB** Apache-2.0 if wire compatibility is strictly required).
  - **Future Phase 2 (true auto-failover):** Add a tiny 3rd-zone witness VPS (`etcd` + Garage metadata node) to enable **Patroni + etcd (MIT/Apache-2.0)** automatic zero-split-brain failover and `rf=3` Garage writes.
- **No app migrations in Phase 1:** Stand up the `data` tier alongside existing databases first (parallel, zero-reinstall migration rule), verify replication/backups, then migrate compatible apps one at a time in follow-up changes (Keycloak first, then Vaultwarden/Woodpecker).
- **Option A locked for Immich & per-app DB compatibility gate:** Extension-coupled, version-pinned app databases (`immich_postgres`: PG 14 + `vectorchord`/`pgvectors`) stay **dedicated/app-coupled** on their host and only send dumps/backups to Garage S3. Every current and future app MUST be evaluated before adoption: shared PG 19 (standard relational) vs. local SQLite + S3 backup/Litestream vs. dedicated sidecar DB. **Live databases MUST NEVER be placed on S3 FUSE mounts** (no POSIX locking/fsync → corruption).
- **XDG `~/.config` compliance (this change & all future changes):** Service config files live under `/home/{{ container_user }}/.config/<service>` (e.g., `garage.toml` → `/home/bmc/.config/garage/garage.toml`), keeping mutable data/blobs/caches on dedicated `virt-main` data volumes (`/var/garage`, `/var/postgres`).
- **Unified TLS S3 endpoint (`s3.baremetalcloud.org`):** Expose Garage S3 (`:3900` only — never `:3901` RPC or `:3903` Admin) via site Caddy (`co-axm1-proxy`, `de-fsn1-proxy`) with `lb_policy first` local-first failover, tuned OWASP Coraza rules (`garage-s3.conf`) disabling body inspection on binary blobs/archives, Let's Encrypt DNS-01 TLS, Blocky mappings on all instances, and **DNS-only** (grey cloud) Cloudflare DNS. `pgBackRest` connects strictly over verified HTTPS (`:443`) with **WAN-optimized S3 backups** (`repo1-bundle=y`, `repo1-block=y`, `compress-type=zst`, `process-max=2` sized for `de-fsn1-db-01`).

## Capabilities

### New Capabilities
- `ha-distributed-datastore`: Dedicated `data` OVN tier (`co-axm1-db-01`, `de-fsn1-db-01`) running Garage S3 and PostgreSQL 19 + pgBackRest as Podman Quadlets with XDG config placement, explicit 2-site quorum guarantees, a per-app DB classification policy (Option A for Immich), and a clear path to 3-site automatic failover.

## Impact

- **Networks added:** `data` on `co-axm1` (`10.0.3.0/24`) and `de-fsn1` (`10.0.250.0/24`), plus `ovn-uplink` route entries, local peerings, and `ovn-ic: data`.
- **Containers added:** `co-axm1-db-01` (`10.0.3.10`) and `de-fsn1-db-01` (`10.0.250.10`).
- **Existing workloads untouched in Phase 1:** `de-fsn1-sec` Postgres and `co-axm1-media` Immich stay running until follow-up per-app migration changes.
- **Host capacity:** `co-axm1` still has `32 GiB` free headroom after adding `co-axm1-db-01` (`4 GiB`). `de-fsn1` needs careful RAM budgeting (`7.00 GiB` → `7.50 GiB` temporarily during migration, then back to **`7.00 GiB`** once Keycloak's Postgres moves off `de-fsn1-sec`).
