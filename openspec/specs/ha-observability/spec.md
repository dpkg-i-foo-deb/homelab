## ADDED Requirements

### Requirement: Zero-paywall Apache-2.0 observability stack on Podman Quadlets
The observability stack SHALL use strictly permissive, zero-paywall FOSS components (Apache-2.0) deployed as rootless Podman systemd Quadlets with no Kubernetes and no Docker Hub dependency (images pulled via `registry.baremetalcloud.org` or `quay.io`/`ghcr.io`). Grafana OSS, Loki, and deprecated Promtail SHALL be retired from `monitoring.yml` and Caddy configs.

#### Scenario: Stack components and licenses comply with homelab constraints
- **WHEN** `ansible/playbooks/monitoring.yml` converges
- **THEN** active services are Perses, Prometheus, Thanos (`sidecar`, `query`, `store`, `compact`), VictoriaLogs, OpenTelemetry Collector Contrib, Alertmanager, and Gatus — zero Grafana/Loki/Promtail units remain running or enabled

### Requirement: Multi-site HA visualization and metrics federation via Garage S3
Perses SHALL run active-active on both `co-axm1-mon` (`10.0.7.10:3000`) and `de-fsn1-mon` (`10.0.255.10:3000`) behind both site Caddy proxies at `https://metrics.baremetalcloud.org` using `lb_policy first` local-first failover and dashboards-as-code provisioned from Git. Prometheus SHALL scrape each site locally (`co-axm1` on `co-axm1-mon`, `de-fsn1` on `de-fsn1-mon`) with Thanos Sidecar uploading 2h blocks over HTTPS (`https://s3.baremetalcloud.org`) to the Garage `observability` bucket, while Thanos Query and Thanos Store on `co-axm1-mon` deduplicate live and historical series.

#### Scenario: Single-site outage preserves dashboard access and local metrics
- **WHEN** either `co-axm1-mon` or `de-fsn1-mon` is unreachable
- **THEN** `https://metrics.baremetalcloud.org` continues serving Perses from the surviving site via Caddy failover, and the surviving Prometheus continues scraping local site targets without interruption

#### Scenario: Garage S3 long-term metrics upload uses declarative TLS credentials
- **WHEN** `monitoring.yml` configures Thanos Sidecar and Thanos Store
- **THEN** Garage `observability` bucket access credentials are provisioned declaratively via Garage Admin API v1 (`ansible.builtin.uri`, `no_log: true`), Thanos connects strictly to `https://s3.baremetalcloud.org` with TLS verification enabled, and long-term TSDB blocks appear in the `observability` bucket

### Requirement: Lightweight centralized logging with VictoriaLogs and OTel Collector
VictoriaLogs SHALL run on `co-axm1-mon` storing mutable log data under `/logs/victorialogs`, replacing Grafana Loki. OpenTelemetry Collector Contrib (`otelcol-contrib`) SHALL collect logs/metrics from site sources (including Caddy logs and container journals) and forward them over OTLP to VictoriaLogs and Prometheus without running deprecated Promtail.

#### Scenario: Logs flow without Promtail or Loki
- **WHEN** a monitored service emits structured logs on `co-axm1` or `de-fsn1`
- **THEN** logs are ingestible and queryable in VictoriaLogs, and zero `promtail` or `loki` containers are deployed

### Requirement: Real homelab, WireGuard (`wg-ovn`), Caddy, and Garage telemetry
Prometheus SHALL scrape live endpoints with zero stale legacy IPs or hostnames:
1. Both hypervisors (`co-axm1-hv-01`, `de-fsn1-hv-01`) for Incus `/1.0/metrics` and `node_exporter` (including `netdev` metrics for `wg-ovn` and `wg-rescue`).
2. Dedicated read-only Caddy `/metrics` listeners on `co-axm1-proxy` (`10.0.5.10`) and `de-fsn1-proxy` (`10.0.253.10`), keeping Admin API locked to `127.0.0.1:2019`.
3. Garage S3 `/metrics` on `co-axm1-db-01` (`10.0.3.10:3903`) and `de-fsn1-db-01` (`10.0.250.10:3903`).
4. Perses SHALL include a dashboard-as-code tracking `wg-ovn` and `wg-rescue` bandwidth (RX/TX bytes/sec), packet rates, errors, and drops across both sites.

#### Scenario: All Prometheus targets report healthy with no legacy targets
- **WHEN** `monitoring.yml` verification runs against Prometheus `/api/v1/targets`
- **THEN** no target references `192.168.8.4`, `public_reverse_proxy`, `private_reverse_proxy`, or Caddy `:2019`, and `wg-ovn` / `wg-rescue` `node_network_*` series exist for both hypervisors

### Requirement: XDG-compliant configuration and de-fsn1 RAM budget safety
All persistent configuration files for observability services (`gatus`, `prometheus`, `thanos`, `alertmanager`, `perses`, `otelcol`, `victorialogs`) SHALL reside under `/home/<container_user>/.config/<service>/` (no new configs under `/var/*`). Mutable data SHALL live on dedicated Incus volumes (`/metrics`, `/logs`) or Podman named volumes. `de-fsn1` total allocated container RAM SHALL remain strictly below `7.6 GiB` physical host RAM without introducing heavy log/trace storage onto `de-fsn1-mon`.

#### Scenario: Config paths comply with XDG and host memory stays un-overcommitted
- **WHEN** `monitoring.yml` and OpenTofu configs are audited
- **THEN** every observability service config file is mounted from `/home/bmc/.config/<service>/`, and `python3 scripts/audit_tofu_limits.py` confirms `de-fsn1-mon` fits safely within `de-fsn1` physical RAM

### Requirement: Tool-agnostic public hostnames and internal-only backend APIs
Public hostnames SHALL describe the function, not the tool: `metrics.baremetalcloud.org` SHALL serve Perses and `status.baremetalcloud.org` SHALL serve Gatus, each behind both Caddy proxies with `lb_policy first` local-first failover, declared as DNS-only records in `ansible/playbooks/public_dns.yml`, and mapped in Blocky split-horizon. Thanos (Query, Store, Sidecar, Compactor), Prometheus, VictoriaLogs, OpenTelemetry Collector, and Alertmanager SHALL NOT receive public hostnames or Caddy vhosts; they SHALL be reached only over OVN by internal address. Thanos SHALL reuse the existing `s3.baremetalcloud.org` endpoint as its object store.

#### Scenario: Only function-named endpoints are published
- **WHEN** `public_dns.yml` and `reverse_proxy.yml` converge
- **THEN** `metrics` and `status` A records exist with `proxied: false`, and no DNS record or Caddy vhost named after `thanos`, `prometheus`, `victorialogs`, `loki`, `grafana`, `otel`, or `alertmanager` exists

### Requirement: Bounded retention for every observability data store
Every stateful observability component SHALL enforce both a time-based and a size-based limit so no disk or bucket grows unbounded:
1. Prometheus local TSDB: `co-axm1-mon` `--storage.tsdb.retention.time=14d` + `--storage.tsdb.retention.size=15GB`; `de-fsn1-mon` `2d` + `1GB`.
2. A single Thanos Compactor (singleton per bucket, on `co-axm1-mon`) SHALL apply `--retention.resolution-raw=30d`, `--retention.resolution-5m=180d`, `--retention.resolution-1h=400d` and delete expired blocks from the Garage `observability` bucket.
3. The Garage `observability` bucket SHALL have a declarative hard quota (`10 GiB`) set via Admin API v1.
4. VictoriaLogs SHALL set `-retentionPeriod=365d` and `-retention.maxDiskSpaceUsageBytes=85GiB` below the `100 GiB` `/logs` volume size.
5. Alert rules SHALL fire when any observability volume, local TSDB, or the `observability` bucket quota exceeds `80%`.

#### Scenario: Expired data is deleted automatically
- **WHEN** metrics blocks exceed their resolution retention or logs exceed `365d` / `85GiB`
- **THEN** the Thanos Compactor removes expired blocks from the bucket, VictoriaLogs drops old partitions, Prometheus prunes local blocks, and disk/bucket usage stays below the configured caps without manual intervention

#### Scenario: Bucket quota protects pgBackRest capacity
- **WHEN** the `observability` bucket reaches its `10 GiB` quota
- **THEN** Garage rejects further observability uploads (alerting fires), local Prometheus keeps scraping, and `pgbackrest` backups retain their remaining Garage capacity

### Requirement: Native Keycloak OIDC authentication on Perses
Perses SHALL enforce native OIDC authentication against the homelab Keycloak realm (`security.enable_auth: true`, `enable_native: false`) reusing the existing vaulted `metrics_client` and `metrics_secret` credentials and Keycloak client in `ansible/playbooks/security.yml`. Perses `config.yml` SHALL be rendered with mode `0600` and `no_log: true`.

#### Scenario: Unauthenticated API access is denied while health checks stay open
- **WHEN** `monitoring.yml` verification probes Perses without credentials
- **THEN** `GET /api/v1/health` returns `200` and `GET /api/v1/globaldatasources` returns `401`
