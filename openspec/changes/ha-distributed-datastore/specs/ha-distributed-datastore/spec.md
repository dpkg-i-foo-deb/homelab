## ADDED Requirements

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
