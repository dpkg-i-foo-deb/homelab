# Design: Verifiable Automatic Upgrades for Podman Quadlets

## Current Update Path (as implemented)

```mermaid
flowchart LR
    UP["Upstream registries (ghcr / quay / Docker Hub / lscr)"] -->|"onDemand sync"| ZOT["Zot (co-axm1-reg / de-fsn1-reg)"]
    ZOT -->|"Caddy :443 registry.baremetalcloud.org"| PODMAN["Podman (bmc) on each container"]
    PODMAN -->|"AutoUpdate=registry label only"| Q["Quadlet unit"]
    T["podman-auto-update.timer (user scope)"] -. "NEVER enabled by Ansible" .-> PODMAN
```

Three independent links can break the chain, and today none are verified:
1. **Trigger** — the user-scope timer is not enabled (**confirmed live on `remote`: `disabled` / `inactive`**).
2. **Auth / URL mismatch** — running `termix` still references the legacy `registry.baremetalcloud.org:443/...` URL, which does not match the canonical `registry.baremetalcloud.org` key in `~/.config/containers/auth.json` (**confirmed live on `remote`: `UPDATED: failed — authentication required`**). Re-applying `remote.yml` moves it to the canonical URL.
3. **Freshness** — confirmed via official Zot v2.1.24 docs that `manifestCheckInterval` is unset by default, so Zot checks upstream on every `onDemand: true` tag request (cached tags cannot go stale indefinitely).

Also confirmed live on `de-fsn1-sec`: PostgreSQL runs **`19.0 (Debian 19.0-2.pgdg13+1)`**, so `security.yml` pins `postgres:19` to prevent accidental major-version jumps.

## Decisions

### D1. Investigate Termix before changing anything
Run read-only diagnostics on `remote` to attribute the failure to trigger, auth, or freshness (or a combination). This prevents fixing a symptom and guarantees the enforcement covers the real cause. Commands are listed in `tasks.md` §0.

### D2. Enable the timer per user from Ansible, owned by `roles/podman`
- `roles/podman` already owns per-user Podman state (lingering, `auth.json`), so it owns `podman-auto-update.timer` for `container_user` too; `roles/quadlet_service` only asserts it in `verify.yml`.
- Use `ansible.builtin.systemd_service` with `scope: user`, `enabled: true`, `state: started` (requires lingering, already enabled).
- Drop-in `~/.config/systemd/user/podman-auto-update.timer.d/10-homelab.conf`:
  ```ini
  [Timer]
  OnCalendar=
  OnCalendar=*-*-* 04:00:00
  RandomizedDelaySec=2h
  Persistent=true
  ```
  `04:00` + up to 2h jitter avoids the `03:00` Woodpecker `deploy-site` run and the `:00` `ghcr.io` / `lscr.io` token-bucket spikes noted in the Zot audit. Final schedule to be confirmed with the user (Open Question 1).

### D3. Zot freshness: configure, then measure
- Confirm on the running `v2.1.24` which knob controls re-checking cached tags under `onDemand: true` (release notes mention a cached-tag check interval). Set it explicitly (target ≤ 6h) on all upstream mirror registries in `templates/zot/config.json.j2` instead of relying on defaults.
- Do **not** enable `pollInterval` for Docker Hub (no catalog, rate limits). For `ghcr`/`quay`/`lscr` keep on-demand plus the re-check interval.
- Peer sync (`onDemand: false`, `pollInterval: 5m`) already refreshes homelab-built images.

### D4. Tag policy
| Category | Policy | Examples |
|---|---|---|
| Stateless apps | Mutable tag via Zot, `AutoUpdate=registry` | `termix:latest`, `navidrome:latest`, `trilium:latest` |
| Channel tags | Keep channel, via Zot | `headscale:stable`, `immich-*:release`, `woodpecker-*:v3`, `gatus:stable` |
| Stateful DBs | **Pin major**, via Zot, `AutoUpdate=registry` | `postgres:17` (confirm current major on `de-fsn1-sec` first) |
| Public bootstrap | Direct public registry, `AutoUpdate=registry` | `ghcr.io/project-zot/zot:latest`, bootstrap Caddy |
| Homelab-built | Scheduled CI rebuild + `AutoUpdate=registry` | `caddy-bmc`, `code-server-bmc`, `ansible-woodpecker` |

`localhost/caddy-custom:latest` cannot use `registry` policy; resolve by switching to `caddy-bmc` from Zot or `AutoUpdate=local` with a rebuild (decide during implementation after reading `reverse_proxy.yml` §124).

### D5. Verification layers
1. `roles/podman/tasks/verify.yml`: native `ansible.builtin.systemd_service` (`scope: user`) asserts `UnitFileState == 'enabled'` and `ActiveState == 'active'`; drop-in present. *(Replaces the initial `command: systemctl --user` draft fixed in `d981ceb`, which lost `XDG_RUNTIME_DIR` under `become_user:` and silenced stderr via `failed_when: false`.)*
2. `roles/quadlet_service/tasks/verify.yml` (imported with `tags: [verify]`): strictly native (`getent`, `slurp`, `assert`) verifying the generated `~/.config/containers/systemd/<name>.container` contains `AutoUpdate=`.
3. `scripts/audit_podman_auto_update.sh`: fleet-wide human-readable report (including `podman auto-update --dry-run`) run from each hypervisor via `incus exec`.

Pre-existing `roles/podman/tasks/main.yml` `loginctl enable-linger` task uses justified list-form `argv:` with `creates: /var/lib/systemd/linger/{{ container_user }}` (no native module exists).

### D6. Scheduled rebuilds
Add a Woodpecker `cron` trigger to `.woodpecker/build-images.yaml` (weekly, e.g., Sunday 02:00) so homelab-built images pick up base-image fixes before the auto-update window.

## Risks & Mitigations
- **Unexpected restarts during the window** → jittered timer, Podman automatic rollback on failed start, staggered schedule away from CI.
- **Breaking upstream releases on mutable tags** → rollback covers start failures only; pin to channel/major where upstream breaks often (decide per service in §3 audit).
- **Zot load spike** → `RandomizedDelaySec` and per-host jitter.
- **Database major upgrades** → pinned major tags; major upgrades become explicit, planned changes.

## Open Questions
1. Preferred auto-update window (proposed `04:00` + 2h jitter, daily)?
2. Should Vaultwarden/Keycloak (security-critical, stateful) auto-update on mutable tags or be pinned to a minor/channel tag?
3. Is a weekly scheduled rebuild of homelab-built images acceptable, or daily?
