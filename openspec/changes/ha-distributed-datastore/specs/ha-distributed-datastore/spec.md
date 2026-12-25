## ADDED Requirements

### Requirement: Dedicated isolated `data` OVN tier across both sites
The system SHALL isolate distributed datastore workloads onto dedicated `data` OVN networks (`co-axm1` `10.0.3.0/24` and `de-fsn1` `10.0.250.0/24`, MTU `1360`, peered via `ovn-ic: data`) separate from `trusted`, `dmz`, `management`, and `monitoring` so OVN ACLs can restrict DB/S3 access strictly to authorized workloads and SSH (`22`) strictly to `management`.

#### Scenario: Datastore instances run on canonical `data` subnets
- **WHEN** OpenTofu applies both environments
- **THEN** `co-axm1-db-01` runs at `10.0.3.10` (`data` `10.0.3.0/24`), `de-fsn1-db-01` runs at `10.0.250.10` (`data` `10.0.250.0/24`), and both reach each other across `ovn-ic: data`

### Requirement: Zero-paywall FOSS datastore stack deployed as Podman Quadlets
The datastore stack SHALL run exclusively as rootless Podman systemd Quadlets using FOSS software with zero paywalls (no Kubernetes, no Docker daemon, no BSL/enterprise-paywalled engines): **Garage** (AGPL-3.0) for S3 object storage, **PostgreSQL 19** for relational data, and **pgBackRest** (MIT) for WAL archiving and backups.

#### Scenario: Garage S3 replicates objects across both sites
- **WHEN** an object is written to Garage on either `co-axm1-db-01` or `de-fsn1-db-01` with `replication_factor = 2`
- **THEN** the object is readable from both sites and all cluster secrets (`rpc_secret`, access keys) are stored in Ansible Vault

#### Scenario: PostgreSQL 19 provides replicated standby and verified S3 backups
- **WHEN** `de-fsn1-db-01` runs as PostgreSQL 19 primary and `co-axm1-db-01` runs as async streaming replica
- **THEN** replication lag stays bounded, WAL segments archive continuously to Garage S3 via `pgBackRest`, and a test restore succeeds before migrating production apps
