# Proposal: Diagnose & Fix Zot Registry 503 Service Unavailable Incident

## Why

**Incident (2026-12-31):** During `monitoring.yml` convergence, **both** `co-axm1-mon` and `de-fsn1-mon` failed simultaneously while pulling `registry.baremetalcloud.org/ghcr/perses/perses:latest` with:

```text
reading manifest latest in registry.baremetalcloud.org/ghcr/perses/perses: received unexpected HTTP status: 503 Service Unavailable
```

Because **both** sites received `503` via their respective local-first Caddy proxies (`co-axm1-proxy` and `de-fsn1-proxy`), this indicates either:
- Both Zot backends (`co-axm1-reg` and `de-fsn1-reg`) crashed/OOM'd, filled storage, or failed Caddy's `health_uri /v2/` (`health_status 401`, `health_timeout 5s`), **or**
- Zot itself returned `503` (e.g., upstream `ghcr.io` failure/rate limit during `onDemand` sync, Trivy/search stall, or concurrency/memory exhaustion).

## What Changes

1. **Read-only live root-cause debug flow** across both Zot instances (`registry` on `co-axm1` and `registry` on `de-fsn1`) and both Caddy proxies (`reverse-proxy`):
   - Service state, restart count, and OOM kills (`systemctl --user status zot`, `dmesg` / `journalctl --user -u zot`).
   - Disk and memory usage (`df -h`, `free -h`, `podman stats --no-stream`).
   - Direct Zot `/v2/` probe bypassing Caddy (`10.0.0.14:5000`, `10.0.254.13:5000`) vs. Caddy `zot.log` status code.
   - Zot `onDemand` sync errors for `ghcr/perses/perses:latest`.
2. **Permanent IaC fix** (scoped strictly to the confirmed root cause once diagnostics are reviewed):
   - Fix resource limits (RAM/disk/CVE scanner memory) if OOM/disk exhaustion occurred.
   - Tune Zot `sync` / Caddy proxy health-check/timeout settings if transient stalls caused Caddy to mark healthy backends down.
   - Add targeted read-only verification assertions (`ansible/playbooks/registry.yml` / role `verify.yml`) so the same failure mode is caught early.

## Capabilities

### New Capabilities
- `zot-registry-resilience`: Ensures both Zot instances remain healthy and responsive under multi-container concurrent pulls with verified memory/disk headroom, clean upstream sync error handling, and accurate Caddy failover health checks.

### Modified Capabilities
- None.

## Impact

- **Zot Registry:** `ansible/playbooks/registry.yml`, `ansible/playbooks/templates/zot/config.json.j2`.
- **OpenTofu (if resources/storage need adjustment):** `infra/environments/cube-server/system-containers/registry.tofu`, `infra/environments/vps-hetzner/default/system-containers/registry.tofu`.
- **Caddy (if health-check/timeout tuning is needed):** `ansible/playbooks/templates/caddy/sites/{home-server,vps}/zot.caddy.j2`.
- **Paused Change:** `ha-observability-stack` remains paused on `feat/propose-ha-observability` until Zot is healthy and this incident is resolved.
