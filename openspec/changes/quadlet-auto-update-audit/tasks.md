# Tasks

> **Safety reminder:** Investigation (§0) is strictly read-only — do not run `podman auto-update` without `--dry-run`, restart units, or change Zot config until the root cause for Termix is recorded. Work on `feat/quadlet-auto-update-audit`; never push unverified changes to `main`. Never print or commit secrets.

## 0. Root-Cause Investigation (Termix on `remote` as canary)

- [x] 0.1 On `remote` (Incus instance `remote`, `10.0.251.10`) as `bmc`: record `systemctl --user is-enabled/is-active podman-auto-update.timer` *(confirmed: `disabled` / `inactive`)*.
- [x] 0.2 Run `podman auto-update --dry-run` as `bmc` on `remote` *(confirmed: `termix.service` reported `failed — authentication required` because running container still uses legacy `registry.baremetalcloud.org:443/...`, which does not match `registry.baremetalcloud.org` in `auth.json`)*.
- [ ] 0.3 Compare digests for Termix: running container image digest (`podman inspect`), Zot digest (`skopeo inspect docker://registry.baremetalcloud.org/ghcr/termix-ssh/termix:latest`), and upstream digest (`skopeo inspect docker://ghcr.io/termix-ssh/termix:latest`) to attribute staleness to Podman vs Zot.
- [x] 0.4 Check `de-fsn1-reg` and `co-axm1-reg` Zot logs for Termix sync/re-check activity and confirm which Zot v2.1.24 setting governs re-checking cached tags under `onDemand: true` *(confirmed via official Zot v2.1.24 docs: `manifestCheckInterval` is unset, so Zot checks upstream on every tag request — cached tags cannot go stale indefinitely)*.
- [ ] 0.5 Run the same timer + `--dry-run` checks on one `co-axm1` container (e.g., `torrent`) to confirm the finding is fleet-wide.
- [x] 0.6 Record the confirmed root cause(s) (trigger / auth / freshness) in `design.md` and resolve Open Questions 1–3 with the user *(confirmed: timer `disabled`/`inactive` + stale `:443` URL mismatch against `auth.json`; Open Questions resolved: daily `04:00` + `2h` jitter; Vaultwarden/Keycloak/Headscale/Gatus/Promtail/Postgres routed through Zot; Zot & Blocky stay direct public bootstrap; `.woodpecker/build-images.yaml` already runs daily cron `0 1 * * *`)*.

## 1. Reusable Audit Helper

- [x] 1.1 Add `scripts/audit_podman_auto_update.sh` (executable, zero secrets) that, per Incus instance via `incus exec ... machinectl shell bmc@`, reports timer enabled/active/next run, last `podman-auto-update` result, `AutoUpdate=` per Quadlet, image reference, local vs registry digest, and image creation age.
- [ ] 1.2 Run it on both hypervisors and record the baseline drift table in `design.md`.

## 2. Role-Owned Enforcement

- [x] 2.1 In `roles/podman/`, enable and start `podman-auto-update.timer` (`scope: user`) for `container_user`, with drop-in `~/.config/systemd/user/podman-auto-update.timer.d/10-homelab.conf` (`04:00` + `2h` jitter, `Persistent=true`) and a daemon-reload handler.
- [x] 2.2 Extend `roles/podman/tasks/verify.yml`: timer enabled + active and drop-in present *(uses native `ansible.builtin.systemd_service` with `scope: user`, fixed in `d981ceb`)*.
- [x] 2.3 Add `roles/quadlet_service/tasks/verify.yml` (imported from `tasks/main.yml` with `tags: [verify]`, `when: not ansible_check_mode`): strictly native (`getent`, `slurp`, `assert`) verifying generated `.container` file contains `AutoUpdate=` *(`podman auto-update --dry-run` lives in `scripts/audit_podman_auto_update.sh`)*.
- [ ] 2.4 Re-enable `force: true` (or equivalent digest check) in `roles/quadlet_service/tasks/image.yml` only if §0 shows Ansible runs should refresh images; otherwise document why the timer alone is sufficient.
- [x] 2.5 Harden pre-existing `roles/podman/tasks/main.yml` `loginctl enable-linger` task with justification comment, list-form `argv:`, and `creates: /var/lib/systemd/linger/{{ container_user }}`.

## 3. Zot Freshness

- [x] 3.1 Confirm cached-tag upstream re-check behavior for `/dockerhub`, `/quay`, `/ghcr`, `/lscr` in `templates/zot/config.json.j2` *(verified: `manifestCheckInterval` unset = check upstream on every tag request; no `pollInterval` for Docker Hub)*.
- [ ] 3.2 Add a `registry.yml` verify assertion that no negative `manifestCheckInterval` disables upstream checks on either registry (optional hardening).

## 4. Image Source & Tag Policy

- [x] 4.1 Route direct Docker Hub/quay/ghcr images through Zot: `headscale` (`vpn.yml`), `vaultwarden`, `postgres`, and `keycloak` (`security.yml`), `promtail` (`reverse_proxy.yml`), `gatus` (`monitoring.yml`) — keeping `blocky` (`dns.yml`) and `zot` (`registry.yml`) as documented public bootstrap exceptions.
- [x] 4.2 Confirm the running PostgreSQL major on `de-fsn1-sec` and pin `postgres` to that major tag via Zot *(confirmed live: `19.0 (Debian 19.0-2.pgdg13+1)` → pinned `postgres:19` in `security.yml`)*.
- [x] 4.3 Add explicit `:latest` tags to `quay/oauth2-proxy/oauth2-proxy` (`knowledge.yml`, `code.yml`).
- [ ] 4.4 Resolve `localhost/caddy-custom:latest` (`reverse_proxy.yml`): migrate to Zot `caddy-bmc` or set `auto_update_strategy: local` with a rebuild path.
- [ ] 4.5 Add a reusable check (extend `scripts/check_registry_refs.sh` or new script) failing on `docker.io/` references and untagged images outside documented exceptions.

## 5. Scheduled Rebuilds of Homelab-Built Images

- [x] 5.1 Woodpecker `cron` trigger in `.woodpecker/build-images.yaml` *(already present: `0 1 * * *` daily at `01:00`, before the `03:00` `deploy-site` and `04:00` auto-update windows)*.

## 6. Rollout & Verification

- [ ] 6.1 `ansible-lint ansible/playbooks/` and `ansible-playbook --syntax-check ansible/playbooks/site.yml` pass.
- [x] 6.2 Canary: apply to `remote` only, then trigger `systemctl --user start podman-auto-update.service` and confirm Termix runs the upstream digest *(verified live: timer scheduled `05:58:45 -05` in the `04:00+2h` window; `termix.service` moved to canonical `registry.baremetalcloud.org/ghcr/termix-ssh/termix:latest`; `podman auto-update --dry-run` and `podman-auto-update.service` succeeded cleanly with `UPDATED: false` and pruned old image)*.
- [ ] 6.3 Roll out `base.yml` + all service playbooks fleet-wide; run `--tags verify` everywhere.
- [ ] 6.4 Re-run `scripts/audit_podman_auto_update.sh` on both hypervisors: zero inactive timers, zero failed runs, zero digest drift after one window.
- [x] 6.5 Audit branch diff for any unapproved `ansible.builtin.command` / `shell` or silent `failed_when: false` *(verified: zero new `command`/`shell` remain on branch; `d981ceb` switched timer check to native `systemd_service`; pre-existing `loginctl` hardened with `argv:` + `creates:`)*.

## 7. Documentation & Archive

- [ ] 7.1 Update `README.md` Mermaid diagrams/tables (CI/CD cron, image flow, workloads) in the same change.
- [ ] 7.2 Mark the ROADMAP task **Audit and enforce automatic Quadlet upgrades** done, sync `openspec/specs/quadlet-auto-update/spec.md`, and archive.
