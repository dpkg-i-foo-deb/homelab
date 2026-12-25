# Tasks

> **Safety reminder:** Plan only during `/openspec-propose`. Measure live RAM/CPU on both hypervisors (§0) **before** lowering any limit. Stop affected containers before adding/modifying `tmpfs:` devices (Incus rejects hot-plugging `tmpfs:`). **Never suggest running full `ansible/playbooks/site.yml` from `bastion`** — run only targeted playbooks (`base.yml`, `monitoring.yml`, etc. with `--limit`).

## 0. Live Baseline Measurements & Decisions

- [x] 0.1 On `de-fsn1-hv-01`: recorded live `nproc` (`4`), `free -h` (`7.6Gi` total / `4.2Gi` used / `3.4Gi` available / `0B` swap), and per-container `Memory (current)` in `design.md`.
- [x] 0.2 On `co-axm1-hv-01`: recorded live `nproc` (`12`), `free -h` (`94Gi` total / `6.9Gi` used / `87Gi` available / `0B` swap), and per-container `Memory (current)` in `design.md`.
- [x] 0.3 Confirm Open Questions 1–3 in `design.md` *(resolved: keep `America/Bogota`, enable `apt-daily.timer` + `apt-daily-upgrade.timer` with `unattended-upgrades`, keep `lock_passwd: false` for now)*.
- [ ] 0.4 Back up anything needed from `monitoring` volumes on both sites before destroy/recreate (confirm Gatus/old data is disposable).

## 1. Update `cloud-init/generic.yml.tftpl` (Both Sites)

- [x] 1.1 Switch `/etc/ssh/sshd_config` overwrite to drop-in `/etc/ssh/sshd_config.d/99-homelab.conf` preserving Debian's default config and `Include`.
- [x] 1.2 Replace deprecated `ChallengeResponseAuthentication no` with `KbdInteractiveAuthentication no`.
- [x] 1.3 Add `systemd-container` and `unattended-upgrades` to `packages:`, remove `telnet`, and align `sudo, adm, systemd-journal` group memberships.
- [x] 1.4 Remove `systemctl disable --now apt-daily.timer` and `apt-daily-upgrade.timer` from `runcmd`, and enable both timers (keep `timezone: America/Bogota` and `lock_passwd: false`).

## 2. Right-Size CPU, RAM, Allowance & Cap `tmpfs:`

- [x] 2.1 Update `infra/environments/vps-hetzner/default/system-containers/*.tofu` (all 8 instances) with approved CPU, `limits.cpu.allowance`, `limits.memory`, explicit `size=` on every `tmpfs:` mount, and add missing `/tmp` + `/var/tmp` `tmpfs:` mounts on `vpn.tofu` and `reverse-proxy.tofu`.
- [x] 2.2 Update `infra/environments/cube-server/system-containers/*.tofu` (all 11 instances) with approved CPU, `limits.cpu.allowance`, `limits.memory`, and explicit `size=` on every `tmpfs:` mount.
- [x] 2.3 Run `./scripts/audit_tofu_limits.py` and confirm `de-fsn1` total ≤ `7.00 GiB` (eliminates `8.93 GiB` overcommit) and `co-axm1` leaves ≥ `35 GiB` headroom. *(Verified: `de-fsn1` = `11 vCPUs | 7,168 MiB (7.00 GiB)`, `co-axm1` = `29 vCPUs | 59,392 MiB (58.00 GiB)` leaving `36 GiB` headroom.)*
- [ ] 2.4 Validate both OpenTofu environments: `tofu -chdir=infra/environments/cube-server validate` and `tofu -chdir=infra/environments/vps-hetzner validate` *(run on `bastion`; `tofu` not installed in devbox)*.

## 3. Dedicated `de-fsn1` `monitoring` Network & Destroy/Rename `monitoring` Containers

- [x] 3.1 Update `infra/environments/cube-server/system-containers/monitoring.tofu`: rename `monitoring` → `co-axm1-mon` (`10.0.7.10`, existing `monitoring` `10.0.7.0/24`) and volumes → `co-axm1-mon-{data,metrics,logs}`.
- [x] 3.2 Create dedicated `de-fsn1` `monitoring` OVN network (`10.0.255.0/24`) in `infra/environments/vps-hetzner/networks/monitoring.tofu`, add `10.0.255.0/24` to `ovn-uplink.tofu`, wire `monitoring_net` through module variables, add local peerings (`dmz`, `management`, `trusted`) + remote `ovn-ic` peering to `co-axm1` `monitoring` (keep `monitoring-mgmt` for Termix).
- [x] 3.3 Update `infra/environments/vps-hetzner/default/system-containers/monitoring.tofu` (`de-fsn1-mon` on `monitoring_net` at `10.0.255.10`, volume `de-fsn1-mon-data`) and `ansible/inventory/production/hosts.yaml` (`10.0.251.11` → `10.0.255.10`).
- [ ] 3.4 Apply OpenTofu on `bastion` (stopping affected containers first for `tmpfs:` updates; verify `tofu plan` touches no unintended networks/peers). *(Hetzner limits/`de-fsn1-mon` rename already applied; re-apply `vps-hetzner` to create `monitoring` network and move `de-fsn1-mon` to `10.0.255.10`, then apply `cube-server`.)*
- [ ] 3.5 Run targeted Ansible playbooks from `bastion`:
  - `ansible-playbook ansible/playbooks/base.yml --limit co-axm1-mon,de-fsn1-mon --ask-vault-pass --ask-become-pass`
  - `ansible-playbook ansible/playbooks/monitoring.yml --ask-vault-pass --ask-become-pass` *(note: check stale targets / Gatus only if Prometheus/Loki are still deferred)*

## 4. Verification, Living Docs & Archive

- [ ] 4.1 Verify on both hypervisors: `incus list` shows `co-axm1-mon` (`10.0.7.10`) / `de-fsn1-mon` (`10.0.255.10`), OS hostnames match, `machinectl shell bmc@` works from first boot, `free -m` inside containers matches limits, and `findmnt` confirms capped `tmpfs:` sizes.
- [x] 4.2 Update `README.md` Mermaid diagrams and reference tables with the new `de-fsn1` `monitoring` network (`10.0.255.0/24`), `co-axm1 ↔ de-fsn1` `ovn-ic: monitoring` peering, and `de-fsn1-mon` IP (`10.0.255.10`).
- [ ] 4.3 Sync `openspec/specs/resource-limits-and-naming/spec.md`, mark ROADMAP task done, and archive `right-size-limits-and-rename-mon`.
