# Tasks

> **Safety reminder:** Plan only during `/openspec-propose`. Measure live RAM/CPU on both hypervisors (§0) **before** lowering any limit. Stop affected containers before adding/modifying `tmpfs:` devices (Incus rejects hot-plugging `tmpfs:`). **Never suggest running full `ansible/playbooks/site.yml` from `bastion`** — run only targeted playbooks (`base.yml`, `monitoring.yml`, etc. with `--limit`).

## 0. Live Baseline Measurements & Decisions

- [ ] 0.1 On `de-fsn1-hv-01`: run `free -m`, `nproc`, and `incus info` / memory usage snapshot across all 8 containers (especially `registry` during/after Trivy scan, `security`, `remote`, and `reverse-proxy`).
- [ ] 0.2 On `co-axm1-hv-01`: run `free -m`, `nproc`, and memory usage snapshot across all 11 containers (confirm `dns-*` RSS, `registry`, `automation`, `streaming`, `monitoring` disk contents).
- [x] 0.3 Confirm Open Questions 1–3 in `design.md` *(resolved: keep `America/Bogota`, enable `apt-daily.timer` + `apt-daily-upgrade.timer` with `unattended-upgrades`, keep `lock_passwd: false` for now)*.
- [ ] 0.4 Back up anything needed from `monitoring` volumes on both sites before destroy/recreate (confirm Gatus/old data is disposable).

## 1. Update `cloud-init/generic.yml.tftpl` (Both Sites)

- [ ] 1.1 Switch `/etc/ssh/sshd_config` overwrite to drop-in `/etc/ssh/sshd_config.d/99-homelab.conf` preserving Debian's default config and `Include`.
- [ ] 1.2 Replace deprecated `ChallengeResponseAuthentication no` with `KbdInteractiveAuthentication no`.
- [ ] 1.3 Add `systemd-container` and `unattended-upgrades` to `packages:`, remove `telnet`, and align `sudo, adm, systemd-journal` group memberships.
- [ ] 1.4 Remove `systemctl disable --now apt-daily.timer` and `apt-daily-upgrade.timer` from `runcmd`, and enable both timers (keep `timezone: America/Bogota` and `lock_passwd: false`).

## 2. Right-Size CPU, RAM, Allowance & Cap `tmpfs:`

- [ ] 2.1 Update `infra/environments/vps-hetzner/default/system-containers/*.tofu` (all 8 instances) with approved CPU, `limits.cpu.allowance`, `limits.memory`, explicit `size=` on every `tmpfs:` mount, and add missing `/tmp` + `/var/tmp` `tmpfs:` mounts on `vpn.tofu` and `reverse-proxy.tofu`.
- [ ] 2.2 Update `infra/environments/cube-server/system-containers/*.tofu` (all 11 instances) with approved CPU, `limits.cpu.allowance`, `limits.memory`, and explicit `size=` on every `tmpfs:` mount.
- [ ] 2.3 Run `./scripts/audit_tofu_limits.py` and confirm `de-fsn1` total ≤ `6.25 GiB` (no overcommit) and `co-axm1` leaves ≥ `30 GiB` headroom.
- [ ] 2.4 Validate both OpenTofu environments: `tofu -chdir=infra/environments/cube-server validate` and `tofu -chdir=infra/environments/vps-hetzner validate`.

## 3. Destroy & Rename `monitoring` Containers

- [ ] 3.1 Update `infra/environments/cube-server/system-containers/monitoring.tofu`: rename `monitoring` → `co-axm1-mon` (`10.0.7.10`) and volumes → `co-axm1-mon-{data,metrics,logs}`.
- [ ] 3.2 Update `infra/environments/vps-hetzner/default/system-containers/monitoring.tofu`: rename `monitoring` → `de-fsn1-mon` (`10.0.251.11`) and volume → `de-fsn1-mon-data`.
- [ ] 3.3 Apply OpenTofu on `bastion` (stopping affected containers first for `tmpfs:` updates; verify `tofu plan` touches no networks/peers).
- [ ] 3.4 Run targeted Ansible playbooks from `bastion`:
  - `ansible-playbook ansible/playbooks/base.yml --limit co-axm1-mon,de-fsn1-mon --ask-vault-pass --ask-become-pass`
  - `ansible-playbook ansible/playbooks/monitoring.yml --ask-vault-pass --ask-become-pass` *(note: check stale targets / Gatus only if Prometheus/Loki are still deferred)*

## 4. Verification, Living Docs & Archive

- [ ] 4.1 Verify on both hypervisors: `incus list` shows `co-axm1-mon` / `de-fsn1-mon`, OS hostnames match, `machinectl shell bmc@` works from first boot, `free -m` inside containers matches limits, and `findmnt` confirms capped `tmpfs:` sizes.
- [ ] 4.2 Update `README.md` Mermaid diagrams and reference tables with the new `co-axm1-mon` / `de-fsn1-mon` Incus names and updated resource totals.
- [ ] 4.3 Sync `openspec/specs/resource-limits-and-naming/spec.md`, mark ROADMAP task done, and archive `right-size-limits-and-rename-mon`.
