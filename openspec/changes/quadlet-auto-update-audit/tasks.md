# Tasks

> **Safety reminder:** Investigation (§0) is strictly read-only — do not run `podman auto-update` without `--dry-run`, restart units, or change Zot config until the root cause for Termix is recorded. Work on `feat/quadlet-auto-update-audit`; never push unverified changes to `main`. Never print or commit secrets.

## 0. Root-Cause Investigation (Termix on `remote` as canary)

- [ ] 0.1 On `remote` (Incus instance `remote`, `10.0.251.10`) as `bmc`: record `systemctl --user is-enabled/is-active podman-auto-update.timer`, `systemctl --user list-timers --all`, and `journalctl --user -u podman-auto-update -n 50`.
- [ ] 0.2 Run `podman auto-update --dry-run` as `bmc` on `remote` and record whether Termix reports `pending`, `false`, or an error (auth/registry).
- [ ] 0.3 Compare digests for Termix: running container image digest (`podman inspect`), Zot digest (`skopeo inspect docker://registry.baremetalcloud.org/ghcr/termix-ssh/termix:latest`), and upstream digest (`skopeo inspect docker://ghcr.io/termix-ssh/termix:latest`) to attribute staleness to Podman vs Zot.
- [ ] 0.4 Check `de-fsn1-reg` and `co-axm1-reg` Zot logs for Termix sync/re-check activity and confirm which Zot v2.1.24 setting governs re-checking cached tags under `onDemand: true`.
- [ ] 0.5 Run the same timer + `--dry-run` checks on one `co-axm1` container (e.g., `torrent`) to confirm the finding is fleet-wide.
- [ ] 0.6 Record the confirmed root cause(s) (trigger / auth / freshness) in `design.md` and resolve Open Questions 1–3 with the user.

## 1. Reusable Audit Helper

- [ ] 1.1 Add `scripts/audit_podman_auto_update.sh` (executable, zero secrets) that, per Incus instance via `incus exec ... machinectl shell bmc@`, reports timer enabled/active/next run, last `podman-auto-update` result, `AutoUpdate=` per Quadlet, image reference, local vs registry digest, and image creation age.
- [ ] 1.2 Run it on both hypervisors and record the baseline drift table in `design.md`.

## 2. Role-Owned Enforcement

- [ ] 2.1 In `roles/podman/`, enable and start `podman-auto-update.timer` (`scope: user`) for `container_user`, with drop-in `~/.config/systemd/user/podman-auto-update.timer.d/10-homelab.conf` (schedule from 0.6) and a daemon-reload handler.
- [ ] 2.2 Extend `roles/podman/tasks/verify.yml`: timer enabled + active and drop-in present.
- [ ] 2.3 Add `roles/quadlet_service/tasks/verify.yml` (imported from `tasks/main.yml` with `tags: [verify]`, `when: not ansible_check_mode`): generated `.container` file contains `AutoUpdate=`, and `podman auto-update --dry-run` exits 0 (list-form `argv`, `changed_when: false`, `check_mode: false`).
- [ ] 2.4 Re-enable `force: true` (or equivalent digest check) in `roles/quadlet_service/tasks/image.yml` only if §0 shows Ansible runs should refresh images; otherwise document why the timer alone is sufficient.

## 3. Zot Freshness

- [ ] 3.1 Set the cached-tag upstream re-check interval explicitly (target ≤ 6h) for `/dockerhub`, `/quay`, `/ghcr`, `/lscr` in `templates/zot/config.json.j2` (no `pollInterval` for Docker Hub).
- [ ] 3.2 Add a `registry.yml` verify assertion that the rendered config contains the freshness setting on both registries.

## 4. Image Source & Tag Policy

- [ ] 4.1 Route direct Docker Hub/quay/ghcr images through Zot: `headscale` (`vpn.yml`), `vaultwarden` and `keycloak` (`security.yml`), `blocky` (`dns.yml`), `promtail` (`reverse_proxy.yml`), `gatus` (`monitoring.yml`) — keeping Zot itself as the public bootstrap exception (confirm `dns.yml` Blocky bootstrap independence before moving it).
- [ ] 4.2 Confirm the running PostgreSQL major on `de-fsn1-sec` and pin `postgres` to that major tag via Zot.
- [ ] 4.3 Add explicit tags to `quay/oauth2-proxy/oauth2-proxy` (`knowledge.yml`, `code.yml`).
- [ ] 4.4 Resolve `localhost/caddy-custom:latest` (`reverse_proxy.yml`): migrate to Zot `caddy-bmc` or set `auto_update_strategy: local` with a rebuild path.
- [ ] 4.5 Add a reusable check (extend `scripts/check_registry_refs.sh` or new script) failing on `docker.io/` references and untagged images outside documented exceptions.

## 5. Scheduled Rebuilds of Homelab-Built Images

- [ ] 5.1 Add a Woodpecker `cron` trigger to `.woodpecker/build-images.yaml` (cadence from 0.6) rebuilding `caddy-bmc`, `code-server-bmc`, `ansible-woodpecker`.

## 6. Rollout & Verification

- [ ] 6.1 `ansible-lint ansible/playbooks/` and `ansible-playbook --syntax-check ansible/playbooks/site.yml` pass.
- [ ] 6.2 Canary: apply to `remote` only, then trigger `systemctl --user start podman-auto-update.service` and confirm Termix runs the upstream digest.
- [ ] 6.3 Roll out `base.yml` + all service playbooks fleet-wide; run `--tags verify` everywhere.
- [ ] 6.4 Re-run `scripts/audit_podman_auto_update.sh` on both hypervisors: zero inactive timers, zero failed runs, zero digest drift after one window.

## 7. Documentation & Archive

- [ ] 7.1 Update `README.md` Mermaid diagrams/tables (CI/CD cron, image flow, workloads) in the same change.
- [ ] 7.2 Mark the ROADMAP task **Audit and enforce automatic Quadlet upgrades** done, sync `openspec/specs/quadlet-auto-update/spec.md`, and archive.
