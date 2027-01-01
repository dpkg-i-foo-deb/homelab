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

## Confirmed Root Cause (2026-12-31, `co-axm1-reg` & `de-fsn1-reg`)

**Both Zot instances are completely healthy** (`ActiveState=active`, `NRestarts=0`, `direct /v2/ HTTP 401`, `de-fsn1-reg` has `726 MiB` available RAM and `19G` free disk).

The `HTTP 503 Service Unavailable` came from Zot translating an upstream `onDemand` sync failure:
```text
failed to request manifest head ghcr.io/perses/perses:latest: unauthorized
on-demand image sync failed: unauthorized access. check credentials
```

- **Actual cause:** `ghcr.io/perses/perses` does **not** exist. Per `github.com/perses/perses`, official Perses images are published on **`quay.io/persesdev/perses`** (and Docker Hub `persesdev/perses`).
- **Resolution:** Fix `perses_image` in `ha-observability-stack` (`monitoring_servers/vars.yml`) to `{{ registry_host }}.{{ internet_host }}/quay/persesdev/perses:latest`. No Zot config, resource, or Caddy change is needed.
- *(Side observation: Zot's Trivy CVE scanner logs `warn: skipping missing child while scanning image index` for non-local multi-arch manifests such as `arm64`; this is harmless when Zot only pulls `amd64` on demand.)*
