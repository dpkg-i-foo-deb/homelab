# Proposal: Zero-Paywall HA Observability Stack

## Why

The current observability stack in `ansible/playbooks/monitoring.yml` is broken and stale:
- Prometheus scrapes dead legacy targets (`192.168.8.4:8443`, `192.168.8.4:9100`), removed inventory hostnames (`public_reverse_proxy`, `private_reverse_proxy`), and Caddy's localhost-only Admin API (`:2019`).
- Grafana OSS and Loki use AGPL-3.0 / Grafana-coupled ecosystems (with Promtail deprecated upstream), and Grafana is deployed only as a single instance on `co-axm1-mon` with no HA failover or dashboards-as-code.
- Configuration files for `gatus` and `prometheus` live under `/var/*` instead of XDG-compliant `~/.config/<service>/`.
- `de-fsn1` (`vps-hetzner`) has only `7.6 GiB` physical RAM (currently `8.00 GiB` allocated across 9 containers after adding `de-fsn1-db-01`), so a heavy multi-service observability clone on `de-fsn1-mon` (`768 MiB`) would cause OOM/overcommit.
- There is no structured telemetry for `wg-ovn` / `wg-rescue` WireGuard utilization, Garage S3, or distributed OTLP logs/traces.

## What Changes

Replace the broken `monitoring.yml` Grafana/Loki/Promtail stack with an **Apache-2.0, zero-paywall, Kubernetes-free, Podman-Quadlet** HA observability architecture split cleanly by site capacity:

- **Visualization (Active-Active HA):** **Perses** (CNCF, Apache-2.0, dashboards-as-code) deployed on both `co-axm1-mon` and `de-fsn1-mon` on port `3000` (avoiding collision with Gatus on `8080`), exposed at `https://metrics.baremetalcloud.org` via both Caddy proxies with `lb_policy first` local-first failover (replacing `grafana.caddy.j2` and retiring Grafana OSS), protected by **native Perses Keycloak OIDC** reusing the existing `metrics_client` / `metrics_secret` vault variables and Keycloak client in `security.yml` (no `oauth2-proxy` sidecar).
- **Metrics (Per-Site Scraping + S3 Long-Term HA):** **Prometheus** (Apache-2.0) running locally on each site (`co-axm1-mon` scrapes `co-axm1`, `de-fsn1-mon` scrapes `de-fsn1`) with a short local TSDB window + **Thanos Sidecar** (Apache-2.0) shipping each completed 2h block to the existing Garage S3 `observability` bucket (`https://s3.baremetalcloud.org`). Thanos has **no database of its own**: the Garage bucket is its long-term store. **Thanos Query** and **Thanos Store Gateway** run on `co-axm1-mon` to merge/deduplicate recent data (from each Prometheus) with historical blocks (from S3), and a single **Thanos Compactor** on `co-axm1-mon` compacts, downsamples, and **deletes expired blocks** from the bucket.
- **Logs (Zero-Paywall, Lightweight):** **VictoriaLogs** (Apache-2.0, single static binary, native OTLP/syslog/HTTP ingestion, built-in web UI) deployed on `co-axm1-mon` (`/logs/victorialogs`), replacing Loki and deprecated Promtail.
- **Telemetry Collection:** **OpenTelemetry Collector Contrib** (`otelcol-contrib`, Apache-2.0) deployed on `co-axm1-mon` (and as a lean agent on `de-fsn1-mon`) receiving OTLP metrics/logs/traces and forwarding to local Prometheus/Thanos and VictoriaLogs.
- **Alerting & Uptime:** **Alertmanager** (Apache-2.0) on `co-axm1-mon` paired with existing **Gatus** (Apache-2.0) on both `co-axm1-mon` and `de-fsn1-mon`, exposed at `https://status.baremetalcloud.org` with local-first Caddy failover.
- **Traces (Deferred / Optional Phase 2):** **Jaeger v2** (Apache-2.0, OTel-native) documented in design as an optional Phase 2 addition on `co-axm1-mon` once metrics + logs stabilize, keeping `otelcol-contrib` trace-ready from day one.
- **Tool-Agnostic Hostnames:** Public names describe the *function*, never the tool, so tools can be swapped without renaming:
  - `metrics.baremetalcloud.org` → Perses (existing `metrics_host`).
  - `status.baremetalcloud.org` → Gatus (new `status_host: status`, added to `public_dns.yml` DNS-only, Blocky split-horizon, and both Caddy profiles).
  - `s3.baremetalcloud.org` → Garage (existing, reused by Thanos as its object store).
  - **Thanos Query, Thanos Store, Prometheus, VictoriaLogs, OTel Collector, and Alertmanager get no public hostname** — they are internal APIs consumed only by Perses/Prometheus over OVN (`hostvars[...]['ansible_host']`), keeping the PromQL/log APIs off the internet.
- **Bounded Data Retention (1-year long-term, no unbounded disk growth):** Every stateful component gets **both** a time limit and a hard size cap:
  - Prometheus local TSDB: `co-axm1-mon` `14d` / `15GB`, `de-fsn1-mon` `2d` / `1GB` (`--storage.tsdb.retention.time` + `--storage.tsdb.retention.size`).
  - Thanos Compactor (Garage bucket): raw `30d`, 5m downsampled `180d`, 1h downsampled `400d` (13 months for year-over-year comparison).
  - Garage `observability` bucket quota: hard `10 GiB` cap (Admin API v1 bucket quotas), leaving `15 GiB` of the `25 GiB` Garage capacity for `pgbackrest` on `de-fsn1-db-01`.
  - VictoriaLogs (`co-axm1-mon` only): `-retentionPeriod=365d` + `-retention.maxDiskSpaceUsageBytes=85GiB` (inside a `100 GiB` `/logs` volume on `cube`'s 2 TB NVMe).
  - Gatus, Alertmanager, Perses: bounded by built-in result/event limits or Git-provisioned config only.
  - Alerts fire at `80%` usage for every volume, local TSDB, and the Garage bucket quota.
- **Real Homelab Scrape Targets:**
  - Incus `/1.0/metrics` and `node_exporter` (including `netdev` for `wg-ovn` and `wg-rescue`) on `co-axm1-hv-01` and `de-fsn1-hv-01`.
  - Dedicated read-only Caddy `/metrics` listener on `co-axm1-proxy` and `de-fsn1-proxy` (leaving Admin API locked to `127.0.0.1:2019`).
  - Garage S3 `/metrics` on `co-axm1-db-01` and `de-fsn1-db-01`.
  - GL.iNet router (`192.168.8.1:9100`) where reachable.
- **XDG & Zero-Drift IaC Compliance:** Migrate `gatus`, `prometheus`, `thanos`, `alertmanager`, `perses`, `otelcol`, and `victorialogs` configs to `~/.config/<service>/` (`container_user`), keep mutable TSDB/log data on dedicated Incus volumes (`/metrics`, `/logs`) or Podman named volumes, declare Garage `observability` S3 key and bucket quota via Admin API v1 (`ansible.builtin.uri`, `no_log: true`), and store all secrets in encrypted Ansible Vault.
- **Resource Safety:** Keep `de-fsn1-mon` strictly within `de-fsn1` physical RAM headroom (no heavy TSDB/log storage on Hetzner). Audit `de-fsn1` limits alongside this change.

## Capabilities

### New Capabilities
- `ha-observability`: Apache-2.0, zero-paywall, multi-site observability stack (Perses, Prometheus + Thanos over Garage S3, VictoriaLogs, OpenTelemetry Collector, Alertmanager, Gatus) with per-site scraping, local-first HA dashboard failover, XDG-compliant configs, and `wg-ovn` / hypervisor / Caddy / Garage telemetry.

### Modified Capabilities
- None (no existing `openspec/specs/` capability defines observability).

## Impact

- **Ansible:** `ansible/playbooks/monitoring.yml`, `ansible/playbooks/reverse_proxy.yml` (Caddy `/metrics` + `perses.caddy.j2` + new `status.caddy.j2`), `ansible/playbooks/public_dns.yml` (DNS-only `status` record), `ansible/playbooks/group_vars/all.yml` (`status_host: status`), `ansible/playbooks/templates/blocky/config.yml.j2` (split-horizon `status`), `ansible/inventory/production/group_vars/monitoring_servers/`, `ansible/playbooks/templates/{perses,prometheus,thanos,victorialogs,otelcol,alertmanager,gatus,caddy}/`, plus role/playbook verification assertions.
- **OpenTofu:** Audit `infra/environments/vps-hetzner/default/system-containers/monitoring.tofu` (verify RAM budget on `de-fsn1` without exceeding `7.6 GiB` physical RAM) and grow `co-axm1-mon-metrics` (`10 → 40 GiB`) and `co-axm1-mon-logs` (`10 → 100 GiB`) in `infra/environments/cube-server/system-containers/monitoring.tofu` on `cube`'s 2 TB NVMe.
- **Garage S3:** Declarative `observability` access key + bucket permissions via Admin API v1 on `de-fsn1-db-01` / `co-axm1-db-01`.
- **Docs:** Full `README.md` sync (all 7 surfaces) verified via `python3 scripts/check_readme_sync.py` before archiving/PR, plus `openspec/ROADMAP.md` updates.
