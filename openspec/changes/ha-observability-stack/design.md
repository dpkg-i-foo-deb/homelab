# Design: Zero-Paywall HA Observability Stack

## Context

Observed repository state:
- `co-axm1-mon` (`10.0.7.10`, `4 vCPUs / 75%`, `8 GiB RAM`): volumes `/home` (`20 GiB`), `/metrics` (`10 GiB`), `/logs` (`10 GiB`). Currently runs Gatus (`:8080`), Prometheus (`:9090`), Loki (`:3100`), Grafana OSS (`:3000`).
- `de-fsn1-mon` (`10.0.255.10`, `1 vCPU / 50%`, `768 MiB RAM`): volume `/home` (`4 GiB`). Currently runs Gatus (`:8080`) only.
- `de-fsn1` hypervisor total (`scripts/audit_tofu_limits.py`): **`8192 MiB (8.00 GiB)` across 9 instances on `7.6 GiB` physical RAM** — already slightly overcommitted since `de-fsn1-db-01` (`1 GiB`) was added. Heavy log/trace storage MUST NOT run on `de-fsn1-mon`.
- `co-axm1` hypervisor total: `62.00 GiB` across 12 instances on `96 GiB` physical RAM (`~34 GiB` headroom).
- Garage S3 `observability` bucket already exists and is exposed over HTTPS at `https://s3.baremetalcloud.org` behind both site Caddy proxies (Coraza tuned for S3).
- `co-axm1-proxy` (`10.0.5.10`) and `de-fsn1-proxy` (`10.0.253.10`) lock Caddy Admin API to `127.0.0.1:2019` and currently run deprecated `promtail`.
- `ansible/playbooks/templates/caddy/sites/*/grafana.caddy.j2` proxies `https://metrics.baremetalcloud.org` → `co-axm1-mon:3000` only (no failover, Hetzner hairpins to `lan.metrics.baremetalcloud.org`).

## Component Selection & Licensing (Zero Paywalls)

| Layer | Chosen Component | License | Port | Placement | Rejected Alternative(s) |
| --- | --- | --- | --- | --- | --- |
| Visualization | **Perses** (CNCF) | Apache-2.0 | `3000` | `co-axm1-mon` + `de-fsn1-mon` (active-active) | Grafana OSS (AGPL-3.0, enterprise-gated features, no native Git-first CRD/JSON dashboard model) |
| Metrics TSDB | **Prometheus** | Apache-2.0 | `9090` | `co-axm1-mon` + `de-fsn1-mon` (per-site scrape) | Single-site Prometheus (SPOF + WAN scrape traffic) |
| Metrics HA / S3 | **Thanos** (`sidecar`, `query`, `store`) | Apache-2.0 | `10901` / `10902` / `10905` | Sidecar on both; Query + Store on `co-axm1-mon` | Mimir / Cortex (AGPL-3.0 or heavier footprint) |
| Logs | **VictoriaLogs** | Apache-2.0 | `9428` | `co-axm1-mon` (`/logs/victorialogs`) | Grafana Loki (AGPL-3.0, heavier S3/WAL/compactor footprint, Promtail deprecation) |
| Collection | **OpenTelemetry Collector Contrib** | Apache-2.0 | `4317` / `4318` | `co-axm1-mon` (gateway) + `de-fsn1-mon` (lean agent) | Promtail (deprecated EOL) |
| Alerting | **Alertmanager** | Apache-2.0 | `9093` | `co-axm1-mon` | Grafana Unified Alerting |
| Uptime / Synthetic | **Gatus** *(existing)* | Apache-2.0 | `8080` | `co-axm1-mon` + `de-fsn1-mon` | Uptime Kuma (MIT, single SQLite node, no HA/declarative config) |
| Traces *(Phase 2)* | **Jaeger v2** (OTel-native) | Apache-2.0 | `16686` | `co-axm1-mon` (deferred until Phase 2) | Grafana Tempo (AGPL-3.0) |

> **Port collision avoided:** Perses defaults to `:8080`, which conflicts with **Gatus (`:8080`)**. Bind Perses explicitly to **`:3000`** (`--web.listen-address=:3000`) to preserve clean Caddy parity with `metrics.baremetalcloud.org`.

## Architecture & Site Topology

```text
                       https://metrics.baremetalcloud.org
                          (Caddy lb_policy first HA)
                      /                                \
        co-axm1-proxy (10.0.5.10)              de-fsn1-proxy (10.0.253.10)
                  |                                        |
        co-axm1-mon (10.0.7.10)               de-fsn1-mon (10.0.255.10)
        ├── Perses :3000 (active)             ├── Perses :3000 (active)
        ├── Gatus :8080                       ├── Gatus :8080
        ├── Prometheus :9090 (local scrape)   ├── Prometheus :9090 (local scrape, 3d local ret.)
        ├── Thanos Sidecar :10901             ├── Thanos Sidecar :10901 (2h blocks -> Garage S3)
        ├── Thanos Query :10902 (federates)   └── OTel Collector (lean forwarder)
        ├── Thanos Store :10905 (Garage S3)
        ├── VictoriaLogs :9428 (/logs)
        ├── OTel Collector :4317/:4318
        └── Alertmanager :9093
                  \                                        /
                   +--> https://s3.baremetalcloud.org <---+
                        (Garage bucket: observability)
```

### Memory Budget (`de-fsn1-mon`)

`de-fsn1-mon` must stay lean so `de-fsn1` doesn't worsen overcommit:
- Gatus: `~40 MiB`
- Perses (stateless): `~60–90 MiB`
- Prometheus (local-only `de-fsn1` targets, `3d` retention, `30s` scrape): `~150–220 MiB`
- Thanos Sidecar: `~40–60 MiB`
- OTel Collector (lean batch-to-CO): `~60–90 MiB`
- **Subtotal:** `~350–500 MiB` inside `de-fsn1-mon`'s `768 MiB` (leave `~250 MiB` OS/Podman headroom). Keep VictoriaLogs, Thanos Query/Store, and Alertmanager strictly on `co-axm1-mon`.

*(Open item to flag during apply: `de-fsn1` total is currently `8.00 GiB` on `7.6 GiB` physical RAM because `de-fsn1-db-01` was added at `1 GiB`; check idle containers on `de-fsn1` or tune `de-fsn1-mon` / `remote` if needed to restore `≤ 7.00 GiB`.)*

## Storage, XDG Paths & Garage S3

### Config Paths (XDG-compliant, owned by `bmc:bmc`)
- `/home/bmc/.config/gatus/` (migrated from `/var/gatus/`)
- `/home/bmc/.config/prometheus/prometheus.yml` (migrated from `/var/prometheus/`)
- `/home/bmc/.config/thanos/objstore.yml` (`0600`, vaulted S3 credentials)
- `/home/bmc/.config/perses/config.yml` + `/home/bmc/.config/perses/dashboards/`
- `/home/bmc/.config/alertmanager/alertmanager.yml`
- `/home/bmc/.config/otelcol/config.yml`

### Mutable Data Paths
- `co-axm1-mon`:
  - `/metrics/prometheus` (Prometheus TSDB, `15d` local retention; long-term in Garage S3)
  - `/metrics/thanos-store` (Thanos Store index cache)
  - `/logs/victorialogs` (VictoriaLogs data, `30d` retention)
  - Podman named volumes: `gatus_data`, `perses_data`, `alertmanager_data`
- `de-fsn1-mon`:
  - Podman named volumes: `gatus_data`, `perses_data`, `prometheus_data` (`3d` local retention; long-term in Garage S3)

### Garage S3 Integration (Declarative Admin API v1)
- Reuse existing `observability` bucket created in `ha-distributed-datastore`.
- Use `ansible.builtin.uri` (`no_log: true`) in `monitoring.yml` (matching `datastore.yml` pattern: `GET /v1/key?list` → `GET /v1/key?id=...&showSecretKey=true` or `POST /v1/key`, then grant read/write/owner on `observability` bucket).
- **Important:** `objstore.yml` points to `endpoint: s3.baremetalcloud.org`, `insecure: false`, `signature_version2: false`, `bucket: observability`, using SigV4 over HTTPS `:443`.
- **Coraza WAF check:** Confirm Thanos S3 `PUT`/`GET`/`HEAD`/`LIST` calls (chunk files, `meta.json`, `.bin`) pass `garage-s3.conf.j2` without false positives; add scoped exclusions only if observed in `coraza_audit.log`.

## Metrics Sources & WireGuard (`wg-ovn`) Dashboard

1. **Hypervisors (`co-axm1-hv-01`, `de-fsn1-hv-01`):**
   - `node_exporter` (`:9100`, bound to management/overlay-reachable address or via restricted rule) with `--collector.netdev` enabled (exposes `node_network_receive_bytes_total`, `node_network_transmit_bytes_total`, packets, errors, drops for `wg-ovn` and `wg-rescue`).
   - Incus `/1.0/metrics` (`:8443` with dedicated metrics cert or trusted listener).
2. **Reverse Proxies (`co-axm1-proxy`, `de-fsn1-proxy`):**
   - Add dedicated read-only Caddy metrics listener (e.g. `:9180` serving `/metrics` only) while keeping Admin API strictly on `127.0.0.1:2019`.
   - Retire `promtail-caddy.yaml.j2` and ship Caddy access/audit logs via `otelcol-contrib` or syslog/filelog receiver to VictoriaLogs.
3. **Datastore (`co-axm1-db-01`, `de-fsn1-db-01`):**
   - Scrape Garage `/metrics` on `:3903` (scoped bearer token or read-only metrics token via Ansible Vault).
4. **Router (`192.168.8.1:9100`):**
   - Keep as optional target only if verified reachable from `co-axm1-mon`.
5. **Perses Dashboards-as-Code:**
   - `homelab-overview.json`: Hypervisor CPU/RAM/disk/load + Incus instance health.
   - `wireguard-wg-ovn.json`: `wg-ovn` and `wg-rescue` RX/TX throughput (bps), packet rates, error/drop rates across `co-axm1-hv-01` ↔ `de-fsn1-hv-01`.
   - `caddy-ingress.json`: Request rate, latency, status codes, Coraza WAF blocks.
   - `garage-s3.json`: Cluster health, S3 request rate, disk usage, cross-site sync lag.

## Caddy Ingress & Timezone

- Replace `grafana.caddy.j2` with `perses.caddy.j2` on both `co-axm1-proxy` and `de-fsn1-proxy` (`metrics.baremetalcloud.org`), configuring `lb_policy first` (`co-axm1-proxy` tries `http://10.0.7.10:3000` then `http://10.0.255.10:3000`; `de-fsn1-proxy` tries `http://10.0.255.10:3000` then `http://10.0.7.10:3000`) with `/api/v1/health` health check.
- Set `TZ=UTC` on observability containers so metrics/logs correlate cleanly; configure `America/Bogota` display timezone inside Perses UI/dashboard defaults.

## Risks & Mitigations

| Risk | Mitigation |
| --- | --- |
| `de-fsn1` memory pressure (`8.00 GiB` on `7.6 GiB` host) | Keep VictoriaLogs, Thanos Query/Store, and Alertmanager strictly on `co-axm1-mon`; run `de-fsn1-mon` with `3d` local Prometheus retention and `30s` scrape interval. |
| Coraza WAF blocks Thanos S3 uploads on `s3.baremetalcloud.org` | Test real `PUT`/`GET` from `thanos-sidecar` through `s3.baremetalcloud.org` and inspect `/var/log/caddy/coraza_audit.log` on both proxies. |
| Port `:8080` collision between Gatus and Perses | Explicitly bind Perses to `:3000` (`--web.listen-address=:3000`). |
| Unbounded `/logs/victorialogs` disk growth | Set explicit `-retentionPeriod=30d` (fitting `co-axm1-mon`'s `10 GiB` `/logs` volume) and alert at `80%` disk usage. |
| Image pull failures from Docker Hub | Mirror/pull Apache-2.0 images via `registry.baremetalcloud.org` (`quay.io` / `ghcr.io` preferred: `quay.io/prometheus/prometheus`, `quay.io/thanos/thanos`, `quay.io/prometheus/alertmanager`, `ghcr.io/perses/perses`, `ghcr.io/open-telemetry/opentelemetry-collector-releases/opentelemetry-collector-contrib`, `ghcr.io/victoriametrics/victoria-logs`). |
| Loss of legacy Grafana dashboards | Keep `grafana.caddy.j2` replacement and Grafana container removal ordered **after** Perses responds healthy on both sites. |
