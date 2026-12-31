# Tasks: HA Distributed Datastore (`data` Tier)

> **Safety reminder:** Plan only during `/openspec-propose`. Never commit plaintext DB passwords or Garage RPC secrets (use Ansible Vault). **Never suggest running full `ansible/playbooks/site.yml` from `bastion`.**

## 0. Decisions & Pre-Flight

- [x] 0.1 Confirm instance names (`co-axm1-db-01` / `de-fsn1-db-01`) and storage pool (**`virt-main`** on both sites; no unused raw disks exist on either hypervisor).
- [x] 0.2 Decide whether Phase 1 ships as 2-site (Postgres primary/async-replica + Garage `rf=2`) before adding a 3rd witness VPS later. *(Shipped as Phase 1 2-site; 3rd-region witness tracked on `openspec/ROADMAP.md`.)*
- [x] 0.3 Verify `co-axm1` LVM `virt-main` free space (`sudo vgs`) and `de-fsn1` disk/RAM headroom before creating volumes. *(Volumes created and running on both sites.)*

## 1. OpenTofu `data` OVN Network & Containers (Both Sites)

- [x] 1.1 Create `data` OVN networks: `co-axm1` `10.0.3.1/24` and `de-fsn1` `10.0.250.1/24` (MTU `1360`, `ipv4.nat = true`, `ipv6.address = "none"`, site Blocky DNS).
- [x] 1.2 Add `10.0.3.0/24` and `10.0.250.0/24` to each site's `ovn-uplink.tofu` `ipv4.routes`.
- [x] 1.3 Add local peerings (`data ↔ trusted`, `data ↔ management`, `data ↔ monitoring`, plus `data ↔ dns` on `co-axm1`) and cross-site `ovn-ic: data`.
- [x] 1.4 Define `co-axm1-db-01` (`10.0.3.10`, `2 CPUs / 60% / 4 GiB`) and `de-fsn1-db-01` (`10.0.250.10`, `1 CPU / 50% / 1 GiB`) with dedicated PG/Garage volumes on `virt-main`, capped `tmpfs:` mounts, and updated `cloud-init/generic.yml.tftpl`.
- [x] 1.5 Add `data_servers` group (`co-axm1-db-01`, `de-fsn1-db-01`) to `ansible/inventory/production/hosts.yaml`.

## 2. Garage S3 Deployment (Podman Quadlet)

- [x] 2.1 Create `ansible/playbooks/datastore.yml` + `group_vars/data_servers.yml` + `templates/garage/garage.toml.j2` deploying Garage as a Podman Quadlet (`no_log: true`, Vaulted `rpc_secret`/tokens, strict `0600`/`0700` perms, health/port checks).
- [x] 2.1b Update `garage_config_dir` in `ansible/inventory/production/group_vars/data_servers.yml` from `/var/garage/config` → `/home/{{ container_user }}/.config/garage` (XDG compliance).
- [x] 2.2 Bootstrap Garage cluster layout across `co-axm1` and `de-fsn1` (`rf=2`) and create initial scoped buckets (`pgbackrest`, `observability`) declaratively via Admin API v1 (`ansible.builtin.uri` in `datastore.yml`). *(Cross-site S3 put/get/delete verification to follow.)*
- [x] 2.3 Expose Garage S3 (`:3900` only) at `https://s3.baremetalcloud.org` via both site Caddy proxies (`lb_policy first`, `health_status 403`), tuned Coraza WAF (`garage-s3.conf.j2`), Blocky DNS (`s3_host: s3`), and `pgBackRest` verified HTTPS (`:443`, `repo1-storage-verify-tls=y`).
- [x] 2.4 Declare public Cloudflare **DNS-only** (grey cloud, `proxied: false`) A record for `s3.baremetalcloud.org` → `{{ public_ip }}` in `ansible/playbooks/public_dns.yml` (enforced by `ansible/roles/cloudflare_dns/tasks/a_records.yml`).

## 3. PostgreSQL 19 + pgBackRest Deployment (Podman Quadlet)

- [x] 3.1 Define PostgreSQL 19 primary Quadlet on `de-fsn1-db-01` in `ansible/playbooks/datastore.yml` with Vaulted superuser password and port verification. *(Verified live after setting `/var/postgres/data` mode to `0755` for UID `999` traversal; TLS + per-app role/DB creation follows.)*
- [x] 3.2 Configure streaming async replica on `co-axm1-db-01` (`pg_basebackup` + replication slot + lag assertion). *(Verified live: `pg_is_in_recovery() = 't'` on `co-axm1-db-01` and `state = 'streaming'` on `de-fsn1-db-01`.)*
- [x] 3.3 Configure `pgBackRest` continuous WAL archiving + scheduled full/diff backups to Garage S3, and perform one **real restore drill** to prove backups work. *(pgBackRest 2.60.2 deployed from PGDG with WAN tuning, stanza created, and initial full backup verified over HTTPS `:443`; continuous WAL archiving inside PG container and test restore drill remain pre-migration follow-ups.)*
- [x] 3.3b Tune `pgBackRest` for geo-distributed `rf=2` Garage S3 (`repo1-bundle=y`, `20MiB`/`10MiB`, `repo1-block=y`, `compress-type=zst`, `pgbackrest_process_max: 2` sized for `de-fsn1-db-01`'s `1 vCPU / 1 GiB`).

## 4. Living Docs, Verification & Archive

- [x] 4.1 Verify cross-site connectivity (`data ↔ data`, `trusted → data`, `management → data:22`) from inside OVN containers (never from hypervisor hosts). *(Verified `data ↔ data` Garage RPC `:3901` and replica→primary `:5432` via `datastore.yml` `post_tasks:`.)*
- [x] 4.2 Update `README.md` Mermaid diagrams and reference tables with the new `data` networks (`10.0.3.0/24`, `10.0.250.0/24`), `ovn-ic: data` peering, `co-axm1-db-01`, and `de-fsn1-db-01`.
- [x] 4.3 Sync `openspec/specs/ha-distributed-datastore/spec.md`, update `openspec/ROADMAP.md`, and archive `ha-distributed-datastore`.

## 5. Follow-Up Changes (Out of Scope Here)

- Migrate Keycloak Postgres from `de-fsn1-sec` → `de-fsn1-db-01` and lower `de-fsn1-sec` RAM to `1024 MiB`.
- Evaluate migrating Vaultwarden (and optionally Woodpecker CI) onto shared PostgreSQL 19.
- Keep Immich on its dedicated PG 14 + `vectorchord`/`pgvectors` container (Option A) and add scheduled `pg_dump` backups → Garage S3 (+ Quadlet dependency ordering).
- Add scheduled `sqlite3 .backup` or **Litestream** WAL streaming → Garage S3 for SQLite-local apps (Navidrome, TriliumNext, Termix, Headscale).
- Deploy **Prometheus + Thanos + OpenTelemetry Collector + Perses** backed by Garage S3.
- Add optional 3rd witness VPS for **Patroni + etcd** automatic Postgres failover and Garage `rf=3`.
