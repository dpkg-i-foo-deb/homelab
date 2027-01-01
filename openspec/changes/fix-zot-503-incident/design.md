# Design: Diagnose & Fix Zot Registry 503 Service Unavailable Incident

## Observed Facts
- Both `co-axm1-mon` and `de-fsn1-mon` failed simultaneously while pulling `registry.baremetalcloud.org/ghcr/perses/perses:latest` with **`HTTP 503 Service Unavailable`**.
- Both Caddy vhosts (`templates/caddy/sites/{home-server,vps}/zot.caddy.j2`) proxy to `co-axm1-reg` (`10.0.0.14:5000`) and `de-fsn1-reg` (`10.0.254.13:5000`) with:
  - `lb_policy first`
  - `lb_try_duration 10s`
  - `health_uri /v2/`
  - `health_status 401`
  - `health_interval 15s`
  - `health_timeout 5s`
  - `fail_duration 30s`
- Resource allocations from OpenTofu (`scripts/audit_tofu_limits.py`):
  - `co-axm1-reg` (`registry`): `4 vCPUs (80%)`, `10 GiB RAM`, `/var/lib/registry` (`40 GiB`).
  - `de-fsn1-reg` (`registry`): `2 vCPUs (50%)`, **`1024 MiB RAM`**.

## Root Cause Hypotheses (To Confirm Live)
- **H1 (OOM / crash on Zot):** `de-fsn1-reg` (`1024 MiB`) and/or `co-axm1-reg` hit memory exhaustion (e.g., Trivy CVE DB + concurrent pulls + `onDemand` sync) and restarted or stalled.
- **H2 (Disk exhaustion on registry volume):** `/var/lib/registry` or `/home` filled up during recent observability pulls (`prometheus`, `thanos`, `otelcol`, `victorialogs`, `alertmanager`).
- **H3 (Caddy health check tripped during slow `onDemand` sync / stall):** Caddy returns `503` when both upstreams fail `health_uri /v2/` within `health_timeout 5s`.
- **H4 (Upstream `ghcr.io` / network / Zot `onDemand` error returning 503):** Zot itself returned `503` while trying to sync `ghcr/perses/perses:latest`.

## Read-Only Diagnostic Flow (No `jq`)
1. Check `zot` service status, restart count, memory, disk, and last 60 journal lines on **both** `registry` containers (`co-axm1` and `de-fsn1`).
2. Probe Zot `/v2/` directly from inside each `registry` container (bypassing Caddy).
3. Inspect the tail of `/var/log/caddy/zot.log` on `reverse-proxy` on both sites for `perses` / `503`.
