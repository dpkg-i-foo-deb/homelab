# Tasks: Zero-Paywall HA Observability Stack

## 1. Prerequisites, Garage S3 Credentials & Capacity Check
- [ ] Verify Garage `observability` bucket exists and declare a scoped `observability` access key + read/write/owner permissions in `ansible/playbooks/monitoring.yml` via Admin API v1 (`ansible.builtin.uri`, `no_log: true`, matching `datastore.yml` `GET /v1/key?list` pattern).
- [ ] Declare a hard `10 GiB` quota on the Garage `observability` bucket via Admin API v1 (`PUT /v1/bucket?id=<id>` with `quotas.maxSize`) and assert it in verification.
- [ ] Grow `co-axm1-mon-metrics` (`10 → 40 GiB`) and `co-axm1-mon-logs` (`10 → 100 GiB`) in `infra/environments/cube-server/system-containers/monitoring.tofu` after confirming free space in `virt-main` on `co-axm1-hv-01`.
- [ ] Audit `de-fsn1` memory budget with `python3 scripts/audit_tofu_limits.py` (currently `8.00 GiB` on `7.6 GiB` physical RAM); confirm `de-fsn1-mon` (`768 MiB`) fits the lean per-site stack (`Gatus`, `Perses`, `Prometheus`, `Thanos Sidecar`, `OTel Collector`) without adding heavy log/TSDB storage.
- [ ] Verify all chosen images (`perses`, `prometheus`, `thanos`, `victoria-logs`, `opentelemetry-collector-contrib`, `alertmanager`, `gatus`) are available via `registry.baremetalcloud.org` or `quay.io` / `ghcr.io` (no Docker Hub dependency) — **known blocker:** `registry.baremetalcloud.org/quay/thanos/thanos:latest` failed (`repository name not known to registry`); pin explicit version tag(s) and verify every image tag pulls cleanly.

## 2. XDG Migration & Legacy Cleanup (`monitoring.yml`)
- [ ] Migrate `gatus` config directory from `/var/gatus/` to `/home/{{ container_user }}/.config/gatus/` and remove stale `/var/gatus/` references.
- [ ] Migrate `prometheus` config directory from `/var/prometheus/` to `/home/{{ container_user }}/.config/prometheus/` and remove stale `/var/prometheus/` references.
- [ ] Remove dead legacy targets (`192.168.8.4:8443`, `192.168.8.4:9100`, `public_reverse_proxy`, `private_reverse_proxy`, Caddy `:2019`) from `monitoring.yml`.

## 3. Deploy Core Observability Stack (`ansible/playbooks/monitoring.yml`)
- [ ] Deploy **Prometheus** + **Thanos Sidecar** on both `co-axm1-mon` (`--storage.tsdb.retention.time=14d`, `--storage.tsdb.retention.size=15GB` on `/metrics/prometheus`) and `de-fsn1-mon` (`2d` / `1GB` on `prometheus_data` volume), with distinct `external_labels` (`site`, `replica`) and Sidecar uploading 2h blocks over HTTPS to `https://s3.baremetalcloud.org` (`observability` bucket).
- [ ] Deploy **Thanos Query** (`:10902`, internal only) and **Thanos Store Gateway** (`:10905`, cache in `/metrics/thanos-store`) on `co-axm1-mon`, federating both sites' Sidecars and historical Garage S3 blocks.
- [ ] Deploy a single **Thanos Compactor** (`:10912`, `--wait`, scratch in `/metrics/thanos-compact`) on `co-axm1-mon` with `--retention.resolution-raw=30d`, `--retention.resolution-5m=180d`, `--retention.resolution-1h=400d`.
- [ ] Deploy **VictoriaLogs** (`:9428`, `-retentionPeriod=365d`, `-retention.maxDiskSpaceUsageBytes=85GiB`, data under `/logs/victorialogs`) on `co-axm1-mon`.
- [ ] Deploy **OpenTelemetry Collector Contrib** (`otelcol-contrib`, config in `/home/{{ container_user }}/.config/otelcol/config.yml`) on `co-axm1-mon` (gateway `:4317/:4318`) and `de-fsn1-mon` (lean forwarder).
- [ ] Deploy **Alertmanager** (`:9093`, config in `/home/{{ container_user }}/.config/alertmanager/alertmanager.yml`) on `co-axm1-mon`, plus Prometheus alert rules for `>80%` usage on `/metrics`, `/logs`, `/home`, local TSDB size, Garage `observability` quota, and `thanos_compact_halted`.
- [ ] Deploy **Perses** (bound explicitly to `:3000` to avoid Gatus `:8080` collision, config + dashboards-as-code in `/home/{{ container_user }}/.config/perses/`) on both `co-axm1-mon` and `de-fsn1-mon`, configured with `TZ=UTC` backend and `America/Bogota` UI timezone.
- [ ] Add Perses dashboards-as-code JSON/YAML files: `homelab-overview`, **`wireguard-wg-ovn`** (`wg-ovn` + `wg-rescue` RX/TX bytes, packets, errors, drops), `caddy-ingress`, `garage-s3`, and `observability-storage` (retention/disk/quota usage).

## 4. Telemetry Producers, Hostnames & Caddy Ingress
- [ ] Deploy `node_exporter` (with `--collector.netdev` enabled) on `co-axm1-hv-01` and `de-fsn1-hv-01` via Ansible (do not disturb OOB access or WireGuard/OVN).
- [ ] Configure Incus `/1.0/metrics` scraping on both hypervisors and Garage S3 `/metrics` scraping (`:3903`) on `co-axm1-db-01` and `de-fsn1-db-01`.
- [ ] Expose a dedicated read-only Caddy `/metrics` listener (e.g. `:9180`) in `ansible/playbooks/reverse_proxy.yml` while keeping Admin API locked to `127.0.0.1:2019`.
- [ ] Replace `ansible/playbooks/templates/caddy/sites/{home-server,vps}/grafana.caddy.j2` with `perses.caddy.j2` (`metrics.baremetalcloud.org`, `lb_policy first` local-first failover to `:3000`, `/api/v1/health`), and update Coraza WAF rules if needed.
- [ ] Add `status_host: status` to `ansible/playbooks/group_vars/all.yml`, a DNS-only `status` record in `ansible/playbooks/public_dns.yml`, Blocky split-horizon mapping in `templates/blocky/config.yml.j2`, and `status.caddy.j2` on both Caddy profiles (`lb_policy first` to Gatus `:8080`).
- [ ] Ensure no DNS record or Caddy vhost is named after a tool (`thanos`, `prometheus`, `victorialogs`, `otel`, `alertmanager`, `grafana`, `loki`).
- [ ] Remove deprecated `grafana`, `loki`, and `promtail` Quadlet units/templates only after Perses, Prometheus/Thanos, and VictoriaLogs pass live health checks.

## 5. Verification Assertions (`monitoring.yml` `post_tasks:`)
- [ ] Assert Perses responds `200` on both `co-axm1-mon:3000` and `de-fsn1-mon:3000` and via `https://metrics.baremetalcloud.org`; assert Gatus responds via `https://status.baremetalcloud.org`.
- [ ] Assert Thanos Query `/api/v1/targets` lists healthy targets for both sites with zero stale legacy IPs/hostnames.
- [ ] Assert `node_network_receive_bytes_total{device="wg-ovn"}` and `node_network_transmit_bytes_total{device="wg-ovn"}` exist for both hypervisors.
- [ ] Assert VictoriaLogs `/health` responds `200` and accepts an ingested test log entry.
- [ ] Assert retention flags are live: Prometheus `/api/v1/status/flags` shows expected `retention.time`/`retention.size`, Thanos Compactor runs with the three `--retention.resolution-*` flags, VictoriaLogs runs with `-retentionPeriod` and `-retention.maxDiskSpaceUsageBytes`, and the Garage `observability` bucket reports the `10 GiB` quota.
- [ ] Confirm Coraza WAF does not block Thanos S3 calls (including Compactor `DELETE`s) on `s3.baremetalcloud.org` (`coraza_audit.log` clean on both proxies).
- [ ] Assert `grafana`, `loki`, and `promtail` systemd services are absent/inactive.
- [ ] Configure native Keycloak OIDC in `templates/perses/config.yml.j2` (`mode: '0600'`, `no_log: true`) reusing `metrics_client` / `metrics_secret` from `group_vars/all.yml`, and assert unauthenticated `GET /api/v1/globaldatasources` returns `401` while `/api/v1/health` returns `200`.
- [ ] Run `ansible-lint ansible/playbooks/` and `ansible-playbook --syntax-check ansible/playbooks/monitoring.yml ansible/playbooks/reverse_proxy.yml` (never suggest full `site.yml`).

## 6. Documentation & Pre-PR / Pre-Archive Sync Gate
- [ ] Update `README.md` **Architecture at a Glance** table if any subnet/service summary changes.
- [ ] Update `README.md` **Section 1** Mermaid diagram if any OVN/peering edge changes.
- [ ] Update `README.md` **Section 2** Mermaid diagram to reflect `metrics.baremetalcloud.org` local-first Perses failover and removal of Grafana/Promtail.
- [ ] Update `README.md` **Section 3** Mermaid diagram (`co-axm1-mon` and `de-fsn1-mon` services: Perses, Prometheus, Thanos, VictoriaLogs, OTel Collector, Alertmanager, Gatus; remove Grafana/Loki/Promtail).
- [ ] Update `README.md` **Section 4** Mermaid diagram if managed host count changes.
- [ ] Update `README.md` **Networks & Subnets** and **Active Containers & Services** tables (`co-axm1-mon`, `de-fsn1-mon`, `co-axm1-proxy`, `de-fsn1-proxy`).
- [ ] Update `README.md` **Active `incus_network_forward` Rules** table if changed.
- [ ] Run `python3 scripts/check_readme_sync.py` and confirm zero drift before archiving or opening a PR.
- [ ] Update `openspec/ROADMAP.md` (check off observability stack, `wg-ovn` VPN tracking, Caddy `/metrics`, and note any completed XDG migrations).
