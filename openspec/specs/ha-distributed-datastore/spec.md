# ha-distributed-datastore Specification

## Purpose

Provide a dedicated, isolated `data` OVN tier across `co-axm1` and `de-fsn1` hosting a zero-paywall, Kubernetes-free FOSS datastore stack (**Garage S3**, **PostgreSQL 19**, and **pgBackRest** over verified HTTPS via Caddy) with XDG-compliant configuration, explicit 2-site quorum semantics, and a clear per-app database placement policy.

## Requirements

### Requirement: Dedicated isolated `data` OVN tier across both sites
The system SHALL isolate distributed datastore workloads onto dedicated `data` OVN networks (`co-axm1` `10.0.3.0/24` and `de-fsn1` `10.0.250.0/24`, MTU `1360`, `ipv4.nat = true`, `ipv6.address = "none"`, peered via `ovn-ic: data`) separate from `trusted`, `dmz`, `management`, and `monitoring` so OVN ACLs can restrict DB/S3 access strictly to authorized workloads, replication ports strictly intra-`data`, and SSH (`22`) strictly to `management`.

#### Scenario: Datastore instances run on canonical `data` subnets and `virt-main` storage
- **WHEN** OpenTofu applies both environments
- **THEN** `co-axm1-db-01` runs at `10.0.3.10` (`data` `10.0.3.0/24`, `2 CPUs / 60% / 4 GiB`, volumes `co-axm1-db-01-{pg,garage}` on `virt-main`), `de-fsn1-db-01` runs at `10.0.250.10` (`data` `10.0.250.0/24`, `1 CPU / 50% / 1 GiB`, volumes `de-fsn1-db-01-{pg,garage}` on `virt-main`), both set explicit `size=` caps on every `tmpfs:` mount, and both reach each other across `ovn-ic: data`

### Requirement: Zero-paywall FOSS datastore stack deployed as Podman Quadlets
The datastore stack SHALL run exclusively as rootless Podman systemd Quadlets using OSI-approved FOSS software with zero paywalls (no Kubernetes, no Docker daemon/Compose, no CockroachDB BSL, no MongoDB SSPL, no MinIO stripped community edition): **Garage** (AGPL-3.0) for S3 object storage, **PostgreSQL 19** (PostgreSQL License) for relational and document (`JSONB` + GIN) workloads, and **pgBackRest** (MIT) for WAL archiving and backups. If a future workload strictly requires the MongoDB wire protocol, **FerretDB** (Apache-2.0) backed by PostgreSQL SHALL be evaluated instead of MongoDB.

#### Scenario: Garage S3 replicates objects across both sites
- **WHEN** an object is written to Garage on either `co-axm1-db-01` or `de-fsn1-db-01` with `replication_factor = 2`
- **THEN** the object is readable from both sites (read HA across the 2 sites) and scoped buckets (`pgbackrest`, `observability`) exist without exposing unauthenticated access

#### Scenario: PostgreSQL 19 enforces TLS, logical isolation, and verified backups
- **WHEN** `de-fsn1-db-01` runs as PostgreSQL 19 primary and `co-axm1-db-01` runs as async streaming replica
- **THEN** TLS (`ssl = on`) is enabled, each application receives a dedicated role and database (no shared superuser), replication lag is verified via Ansible, WAL segments archive continuously to Garage S3 via `pgBackRest`, and a test restore succeeds before migrating production applications

### Requirement: Honest 2-site quorum semantics and secret protection
Phase 1 (2 sites only) SHALL NOT enable automatic database failover without a 3rd quorum witness (preventing split-brain); failover MUST remain controlled manual promotion until a 3rd witness VPS enables **Patroni + etcd** and Garage `rf=3` in a follow-up change. All datastore credentials (PostgreSQL passwords, replication credentials, Garage `rpc_secret`, S3 keys) SHALL be stored in Ansible Vault, rendered with strict file permissions, and templated with `no_log: true`.

#### Scenario: Parallel rollout preserves existing databases and secrets
- **WHEN** the `data` tier is deployed in Phase 1
- **THEN** existing databases (`de-fsn1-sec` Postgres, `co-axm1-media` Immich) remain untouched until per-app follow-up migration changes, and zero plaintext credentials exist in Git

### Requirement: Per-app database placement policy and no S3-FUSE live databases
Every current and future homelab application SHALL be evaluated before onboarding against three categories: (1) standard relational apps supporting PostgreSQL (Keycloak, Vaultwarden, Woodpecker) target the shared PostgreSQL 19 `data` tier; (2) SQLite-only or single-node apps (Navidrome, TriliumNext, Termix, Headscale) keep SQLite local and back up/stream WAL to Garage S3 via `sqlite3 .backup` or Litestream; (3) extension-coupled or version-pinned databases (e.g., Immich's PG 14 + `vectorchord`/`pgvectors`) and bootstrap/observability services (DNS, Caddy, Zot, Gatus) remain dedicated/local (with `pg_dump` backups to Garage S3 where stateful). Live databases MUST NEVER be placed on S3 FUSE mounts.

#### Scenario: Immich remains dedicated and app-coupled (Option A)
- **WHEN** the shared PostgreSQL 19 cluster is deployed on `de-fsn1-db-01` and `co-axm1-db-01`
- **THEN** `immich_postgres` remains a dedicated container on `co-axm1-media` decoupled from shared PG 19 upgrades, targeting Garage S3 only for scheduled `pg_dump` backups

### Requirement: XDG-compliant service configuration placement
Service configuration files for this change and all future changes SHALL be stored under `/home/{{ container_user }}/.config/<service>/` (not `/var/<service>/config`), while mutable databases, metadata, and object blobs remain on dedicated `virt-main` data volumes.

#### Scenario: Garage configuration lives under XDG ~/.config
- **WHEN** `datastore.yml` configures Garage on `data_servers`
- **THEN** `garage.toml` is rendered at `/home/{{ container_user }}/.config/garage/garage.toml` (`0600`) and mounted read-only into the Garage Quadlet container while `/var/garage/data` and `/var/garage/meta` stay on the `virt-main` volume

### Requirement: Garage S3 is exposed over verified TLS with local-first Caddy failover
Garage S3 (port `3900` only — never RPC `3901` or Admin `3903`) SHALL be exposed at `https://s3.baremetalcloud.org` through site Caddy (`co-axm1-proxy`, `de-fsn1-proxy`) using `lb_policy first` (local site primary, remote site fallback, `health_uri /`, `health_status 403`), SigV4 authentication enforced on every request, tuned OWASP Coraza rules (`garage-s3.conf`) disabling request-body buffering for binary blobs/archives, Blocky DNS entries across all DNS profiles, and DNS-only (grey cloud) Cloudflare DNS. `pgBackRest` SHALL connect strictly over verified HTTPS (`:443`, `repo1-storage-verify-tls=y`).

#### Scenario: pgBackRest backs up to Garage S3 over verified HTTPS
- **WHEN** `datastore.yml` runs `pgbackrest --stanza=main stanza-create` and full backup on `de-fsn1-db-01`
- **THEN** traffic flows to `https://s3.baremetalcloud.org:443` through Caddy (SigV4 authenticated, Coraza allowing binary PUT/GET/DELETE), TLS verification succeeds, and at least one backup is recorded in `pgbackrest info`

#### Scenario: pgBackRest bundles and compresses backups for WAN latency
- **WHEN** `pgbackrest.conf` is rendered on `de-fsn1-db-01`
- **THEN** `repo1-bundle=y` (`20MiB`/`10MiB`), `repo1-block=y`, `compress-type=zst`, and `process-max=2` are enabled so tiny 8 KB Postgres files are bundled into fewer S3 objects and uploaded concurrently without exceeding `de-fsn1-db-01`'s `1 vCPU / 1 GiB` envelope
