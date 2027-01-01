## ADDED Requirements

### Requirement: Both Zot registry backends remain healthy and available under concurrent pulls
Both `co-axm1-reg` (`10.0.0.14:5000`) and `de-fsn1-reg` (`10.0.254.13:5000`) SHALL have sufficient memory, storage, and Caddy health-check/timeout headroom to serve concurrent multi-host image pulls and `onDemand` upstream syncs without OOM kills, disk exhaustion, or false-positive `503 Service Unavailable` responses.

#### Scenario: Concurrent pulls from both sites succeed without 503
- **WHEN** `co-axm1-mon` and `de-fsn1-mon` pull newly requested `ghcr.io` / `quay.io` / `docker.io` images simultaneously via `registry.baremetalcloud.org`
- **THEN** Zot serves the manifests and blobs with HTTP `200`, zero OOM kills, and zero Caddy `503` responses

#### Scenario: Registry health verification catches degraded Zot backends
- **WHEN** Zot verification runs
- **THEN** direct `/v2/` health checks and storage/memory headroom assertions confirm both Zot backends are running cleanly and reachable through Caddy
