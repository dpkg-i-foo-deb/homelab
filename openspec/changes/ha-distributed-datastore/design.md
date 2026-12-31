# Design: HA Distributed Datastore (`data` Tier)

## 1. Enterprise Networking Model: Why a Dedicated `data` Tier?

In enterprise and regulated 3-tier / zero-trust architectures, **databases and object stores never sit on the general `trusted` app subnet**:

| Tier | Trust / Exposure | What Lives Here | Allowed Inbound |
|---|---|---|---|
| `dmz` | Internet / LAN edge | Caddy (`reverse-proxy`) | `80/443` public/LAN |
| `trusted` | App / workload tier | Keycloak, Vaultwarden, Trilium, Immich, Zot, `code-server` | From `dmz` (specific HTTP ports) |
| `management` | Control plane | `bastion`, `automation`, `termix` | Operator SSH / CI |
| `monitoring` | Observability | `co-axm1-mon`, `de-fsn1-mon` (Perses, Prometheus, Thanos, OTel) | Telemetry ingest from workloads |
| **`data`** *(new)* | **Restricted crown-jewel state** | **`co-axm1-db-01`, `de-fsn1-db-01` (Garage, PostgreSQL 19, pgBackRest)** | **DB/S3 ports strictly from authorized apps; replication intra-`data`; SSH `22` only from `management`** |

Why this beats putting DBs on `trusted`:
- **Blast-radius isolation:** If an app container on `trusted` is compromised, it cannot freely scan/reach other apps' databases, Garage admin APIs, or replication ports once OVN ACLs are applied.
- **Clean, auditable ACLs:** One rule set for all state (`trusted → data:5432`, `monitoring/trusted → data:3900`, `data ↔ data` replication, `management → data:22`).
- **Symmetry with `monitoring`:** Mirrors the exact same security pattern already deployed on both sites.

## 2. Subnets, IPs & Peerings (Verified Non-Overlapping)

| Site | Network | CIDR | MTU | Instance | IP |
|---|---|---|---|---|---|
| `co-axm1` | `data` | **`10.0.3.0/24`** *(free slot between `dns` `.2` & `torrent` `.4`)* | `1360` | **`co-axm1-db-01`** | **`10.0.3.10`** |
| `de-fsn1` | `data` | **`10.0.250.0/24`** *(free slot before `management` `.251`; distinct from `wg-ovn` `10.250.0.0/24`)* | `1360` | **`de-fsn1-db-01`** | **`10.0.250.10`** |

- **Cross-site peering:** `ovn-ic: data` (`co-axm1` `data` ↔ `de-fsn1` `data`).
- **Local peerings (both sites):** `data ↔ trusted`, `data ↔ dmz` *(outbound `443` to `registry.baremetalcloud.org` via Caddy)*, `data ↔ management`, `data ↔ monitoring` (plus `data ↔ dns` on `co-axm1`).
- **`ovn-uplink` routes:** Append `10.0.3.0/24` (`co-axm1`) and `10.0.250.0/24` (`de-fsn1`).
- **Avoids** retired forbidden subnets `10.0.6.0/24` and `10.0.252.0/24`.

## 3. Honest 2-Site Quorum Reality & Technology Choice

### Rejected Options
- **CloudNativePG / Zalando Operator:** Requires Kubernetes (banned).
- **CockroachDB:** Moved off Apache-2.0 to BSL/Enterprise license (paywall/license constraint) and needs 4–8 GiB RAM per node; dislikes ~150–200 ms CO ↔ DE RTT.
- **MongoDB:** Uses **SSPL** (rejected by OSI as non-FOSS), heavy WiredTiger RAM footprint on `de-fsn1`, and **no homelab workload requires it**. If document storage is ever needed, **PostgreSQL `JSONB` + GIN** handles it natively (or **FerretDB** Apache-2.0 on top of Postgres if a future app strictly requires the MongoDB wire protocol).
- **YugabyteDB / TiDB:** Too heavy for `de-fsn1` (`7.6 GiB` RAM total) and 2-site WAN latency.
- **MinIO:** Removed admin UI features from AGPL community edition in 2025 (enterprise upsell/paywall concerns).

### Selected FOSS Stack (Zero Paywalls, Native Podman Quadlets, Low RAM)

| Layer | Software | License | Phase 1 (2 sites now) | Phase 2 (+3rd tiny witness) |
|---|---|---|---|---|
| **Object Storage (S3)** | **Garage** | AGPL-3.0 | `rf=2` across `co-axm1-db-01` + `de-fsn1-db-01` (**full read HA**; writes need both nodes online) | `rf=3` with 3rd-zone witness (**full read+write HA**) |
| **Relational DB** | **PostgreSQL 19** | PostgreSQL License | Primary on `de-fsn1-db-01` (low latency to Keycloak/Vaultwarden/Trilium) + async streaming replica on `co-axm1-db-01` | **Patroni + etcd** (MIT/Apache-2.0) automatic zero-split-brain failover |
| **DB Backups & PITR** | **pgBackRest** | MIT | Continuous WAL archiving + nightly full/diff backups to **Garage S3** | Same (S3-backed PITR across 3 zones) |

> **Critical honesty note:** With only **2 sites**, automatic failover is mathematically unsafe (2/2 quorum means losing either site either halts writes or causes split-brain). Phase 1 gives **zero-split-brain primary + hot standby + S3 WAL backups** with controlled manual promotion; adding a cheap 3rd witness VPS later (€3–4/mo or free tier) unlocks true automatic HA for **both** Garage and Postgres.

## 4. Ports & Future OVN ACL Matrix

| Port | Service | Allowed Sources |
|---|---|---|
| `22/tcp` | SSH | `management` only |
| `3900/tcp` | Garage S3 API | `trusted`, `monitoring`, `management` (backups) |
| `3901/tcp` | Garage Cluster RPC | `data` nodes only (`10.0.3.10`, `10.0.250.10`) |
| `3903/tcp` | Garage Admin / Metrics | `management`, `monitoring` (scrape) |
| `5432/tcp` | PostgreSQL 19 | Authorized `trusted` app hosts + `data` nodes (replication) |
| `8008/tcp` | Patroni REST *(Phase 2)* | `data` nodes + `monitoring` |
| `2379–2380/tcp` | `etcd` *(Phase 2)* | `data` + witness only |

## 5. Sizing & Storage Pools

| Instance | CPU / Allow / RAM | Storage Volumes (`virt-main` on both sites) | Host Impact |
|---|---|---|---|
| **`co-axm1-db-01`** | `2` / `60%` / `4 GiB` | `co-axm1-db-01-pg` (`20 GiB`), `co-axm1-db-01-garage` (`60 GiB`) on `virt-main` (LVM) + capped `tmpfs:` (`/tmp`, `/var/tmp`, `/var/log/journal`) | `co-axm1` drops from `36 GiB` → `32 GiB` free headroom |
| **`de-fsn1-db-01`** | `1` / `50%` / `1 GiB` | `de-fsn1-db-01-pg` (`10 GiB`), `de-fsn1-db-01-garage` (`30 GiB`) on `virt-main` (`btrfs`) + capped `tmpfs:` | **Tight on `7.6 GiB` host!** During parallel migration total hits `8.00 GiB` limit (`~6.2 GiB` actual use); once Keycloak's Postgres moves off `de-fsn1-sec` (`1536` → `1024 MiB`), total settles near `7.50 GiB` (recommend upgrading Hetzner RAM later if more DBs/apps move) |

## 6. Security, XDG Config Layout, SQLite/S3 Policy & Complete Service Audit

- **XDG `~/.config` requirement (mandatory for this and all future changes):** Service configuration files MUST live under `/home/{{ container_user }}/.config/<service>/` (e.g., `garage.toml` → `/home/bmc/.config/garage/garage.toml`), while mutable databases, metadata, and object blobs stay on dedicated `virt-main` data paths (`/var/garage`, `/var/postgres`). *(Existing `group_vars/data_servers.yml` currently sets `garage_config_dir: '/var/garage/config'` — flagged in `tasks.md` to migrate.)*
- **Zero-reinstall, parallel rollout:** Both `db-01` containers come up alongside `de-fsn1-sec`'s existing Postgres.
- **Per-app logical isolation:** One Postgres role + one database per app (never a shared superuser).
- **TLS:** Enable TLS on Postgres (`ssl = on`) and internal Garage RPC uses Garage's native cluster `rpc_secret` (stored in Ansible Vault).
- **S3 is NOT a POSIX filesystem:** **Never** mount Garage S3 via FUSE (`rclone mount`/`s3fs`) for live SQLite or PostgreSQL files — S3 lacks byte-range random writes, `fsync()`, and POSIX file locks, which guarantees write amplification and silent corruption. Use Garage S3 **only** over its native HTTP API for immutable blobs, observability blocks (Thanos), `pgBackRest` WAL/backups, and **Litestream** SQLite WAL streaming.
- **Per-app DB compatibility gate (required for every future app):** Evaluate (1) native Postgres support without custom pinned extensions → shared PG 19; (2) SQLite-only → local file + `sqlite3 .backup`/Litestream to Garage S3; (3) extension-coupled or bootstrap/observability app → keep dedicated/local.

### Complete Audit of Currently Deployed Homelab Services

| Service | Host | Current DB / Storage | Shared PG 19 Fit? | Decision |
|---|---|---|---|---|
| **Keycloak** | `de-fsn1-sec` | PG 19 (`postgres_keycloak`) | **Yes** *(already PG 19)* | **Migrate → shared PG 19** (`de-fsn1-db-01`) |
| **Vaultwarden** | `de-fsn1-sec` | SQLite (`vaultwarden`) | **Yes** (`DATABASE_URL`) | **Migrate → shared PG 19** *(critical secrets; gains PITR + replica)* |
| **Woodpecker CI** | `co-axm1-ci` | SQLite (`woodpecker_data`) | **Yes** (`WOODPECKER_DATABASE_DRIVER`) | **Migrate → shared PG 19** *(optional follow-up)* |
| **Headscale** | `de-fsn1-vpn` | SQLite (`headscale_data`) | **Yes** *(optional)* | **Keep SQLite + S3 backup/Litestream** *(single control plane)* |
| **Immich** | `co-axm1-media` | **PG 14 + `vectorchord` + `pgvectors`** | **No** *(version/extension-coupled)* | **Option A: Keep dedicated** on `co-axm1-media` + `pg_dump` → Garage S3 |
| **Navidrome** | `co-axm1-media` | SQLite (`navidrome_config`) | **No** *(SQLite-only)* | **Keep SQLite + backup/Litestream → Garage S3** |
| **TriliumNext** | `de-fsn1-km` | SQLite (`trilium_data`) | **No** *(SQLite-only)* | **Keep SQLite + backup/Litestream → Garage S3** |
| **Termix** | `de-fsn1-remote` | SQLite (`termix_data`) | **No** *(app-local state)* | **Keep SQLite + backup/Litestream → Garage S3** |
| **Gatus** | `co-axm1-mon`, `de-fsn1-mon` | SQLite (`gatus_data`) | **No** *(avoid circular outage)* | **Keep local SQLite** |
| **qBittorrent** | `torrent` | File config (`qbittorrent_data`) | **No** | **Keep local** |
| **Zot** | `*-reg` | Local FS + BoltDB | **No** *(active-active sync)* | **Keep local** (already HA) |
| **Blocky DNS** | `dns-*` | Stateless + cache | **No** *(must stay independent)* | **Keep local** |
| **Caddy** | `*-proxy` | Local certs / config | **No** *(bootstrap)* | **Keep local** |
| **code-server** | `co-axm1-code` | Workspace volume | **No** | **Keep local** |

- **Migration order (separate follow-up changes):**
  1. Garage buckets for `pgBackRest`, **Thanos/observability**, and app backups (Litestream / `pg_dump`).
  2. Keycloak (`de-fsn1-sec` → `de-fsn1-db-01`, reclaiming ~`512 MiB` on `de-fsn1-sec`).
  3. Vaultwarden (and optionally Woodpecker CI) → shared PG 19.
  4. Scheduled SQLite backups/Litestream → Garage S3 for Navidrome, TriliumNext, Termix, Headscale, and `pg_dump` → Garage S3 for Immich's dedicated Postgres.

## 7. Decisions & Remaining Open Question

1. **Naming (resolved):** Confirmed **`co-axm1-db-01`** (`10.0.3.10`) and **`de-fsn1-db-01`** (`10.0.250.10`).
2. **Storage pool (resolved):** Use **`virt-main`** on both sites (no unused raw disks exist on either hypervisor).
3. **Immich DB (resolved):** **Option A** — keep `immich_postgres` dedicated/app-coupled on `co-axm1-media` with backups to Garage S3.
4. **XDG config placement (resolved):** Config files in `/home/{{ container_user }}/.config/<service>/` for this change and all future changes.
5. **3rd witness timing (open):** Plan **Phase 1** (2-site Postgres primary/async-replica + Garage `rf=2`) first, or budget a tiny 3rd witness VPS up front for immediate Patroni + Garage `rf=3`?

## 8. Unified TLS S3 Endpoint (`s3.baremetalcloud.org`)

Because `pgBackRest` strictly refuses plain HTTP for S3 (`pgbackrest/pgbackrest#2357`), Garage S3 (`:3900` only — never `:3901` RPC or `:3903` Admin) is fronted by **both** site Caddy proxies:

- **`co-axm1-proxy`** (`templates/caddy/sites/home-server/garage-s3.caddy.j2`): `lb_policy first` → `http://10.0.3.10:3900` (primary), `http://10.0.250.10:3900` (fallback).
- **`de-fsn1-proxy`** (`templates/caddy/sites/vps/garage-s3.caddy.j2`): `lb_policy first` → `http://10.0.250.10:3900` (primary), `http://10.0.3.10:3900` (fallback).
- **Health checks:** `health_uri /`, `health_status 403` (unauthenticated Garage S3 always returns `403 Forbidden` because SigV4 authentication is enforced on every request).
- **OWASP Coraza WAF** (`templates/caddy/waf/rules/garage-s3.conf.j2`, rule ID `900210`): allows S3 HTTP methods/binary `Content-Type`s and disables `requestBodyAccess` so large backup blobs and compressed archives are never buffered or falsely blocked.
- **DNS:** `s3_host: s3` in `group_vars/all.yml`, mapped to `blocky_reverse_proxy_target` on **all** Blocky DNS profiles (`de-fsn1` & `co-axm1`), and **DNS-only** (grey cloud) on Cloudflare — Cloudflare Proxy is forbidden across the homelab.
- **`pgBackRest`:** `repo1-s3-endpoint=s3.baremetalcloud.org`, `repo1-storage-port=443`, `repo1-storage-verify-tls=y`, `repo1-s3-uri-style=path`.
- **`pgBackRest` WAN optimization (DE ↔ CO `rf=2`):** Measured baseline with serial `process-max=1` and unbundled files was ~`380 ms` per 8 KB file across `wg-ovn`. Enabled `repo1-bundle=y` (`repo1-bundle-size=20MiB`, `repo1-bundle-limit=10MiB`), `repo1-block=y`, `compress-type=zst`, and `pgbackrest_process_max: 2` (conservative for `de-fsn1-db-01`'s `1 vCPU / 50% / 1 GiB` budget; configurable in `data_servers/vars.yml` if upgraded).
