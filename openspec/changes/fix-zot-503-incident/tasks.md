# Tasks: Diagnose & Fix Zot Registry 503 Service Unavailable Incident

## 1. Live Root-Cause Diagnostics (Read-Only)
- [ ] Check `zot` unit status, restarts, journal (`perses`/`503`/`oom`/`error`), `df -h`, and `free -h` on `registry` (`co-axm1`).
- [ ] Check `zot` unit status, restarts, journal (`perses`/`503`/`oom`/`error`), `df -h`, and `free -h` on `registry` (`de-fsn1`).
- [ ] Probe `http://127.0.0.1:5000/v2/` inside both `registry` containers to distinguish Caddy-generated `503` vs. Zot-generated `503`.
- [ ] Tail `/var/log/caddy/zot.log` on `reverse-proxy` (both sites) for `perses` and `503`.
- [ ] Record the confirmed root cause in `design.md` before modifying production configs.

## 2. Permanent IaC Fix
- [ ] Apply the targeted fix for the confirmed root cause in `registry.yml`, `templates/zot/config.json.j2`, `zot.caddy.j2`, and/or `registry.tofu`.
- [ ] Add targeted read-only health/headroom verification assertions (no legacy hardcoding).

## 3. Verification & Archive
- [ ] Confirm `registry.baremetalcloud.org/ghcr/perses/perses:latest` pulls cleanly from both `co-axm1-mon` and `de-fsn1-mon`.
- [ ] Confirm zero `503` responses in Caddy `zot.log` and healthy Zot instances on both sites.
- [ ] Sync spec, archive change, run `python3 scripts/check_readme_sync.py`, and open PR.
