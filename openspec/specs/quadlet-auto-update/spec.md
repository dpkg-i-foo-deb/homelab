# quadlet-auto-update Specification

## Purpose

Guarantees that every Podman Quadlet service across `co-axm1` and `de-fsn1` automatically and verifiably upgrades to the latest published image for its declared tag within a bounded window, so CVE fixes reach production without manual intervention, while stateful services are protected from breaking major-version jumps.

## Requirements

### Requirement: Every container user runs the Podman auto-update timer
Ansible SHALL declaratively enable and start `podman-auto-update.timer` in the `systemd --user` scope of `container_user` (`bmc`) on every host that deploys a Quadlet, with a staggered randomized schedule, and SHALL NOT rely on manual `systemctl --user enable` steps.

#### Scenario: Fresh or existing host converges with an active timer
- **WHEN** a playbook deploys any service through `roles/quadlet_service`
- **THEN** `systemctl --user is-enabled podman-auto-update.timer` returns `enabled` and `is-active` returns `active` for `bmc`, with a `RandomizedDelaySec` so hosts do not all hit Zot at `00:00`

#### Scenario: Read-only verification catches a disabled timer
- **WHEN** `tasks/verify.yml` runs (`tags: [verify]`, not check mode)
- **THEN** it fails the play if the timer is disabled/inactive or if any deployed Quadlet unit lacks an `AutoUpdate=` setting

### Requirement: Registry mirror freshness precedes the auto-update window
`co-axm1-reg` and `de-fsn1-reg` SHALL re-validate cached mutable upstream tags (e.g., `latest`, `stable`, `release`, `v3`) against upstream within a bounded interval shorter than the auto-update timer period, so `podman auto-update` never compares against a stale mirror digest.

#### Scenario: New upstream release reaches a container through Zot
- **WHEN** upstream publishes a new digest for a tag consumed via `registry.baremetalcloud.org/<mirror>/<image>:<tag>`
- **THEN** within one Zot freshness interval plus one auto-update timer period, the running container uses the new digest (or Podman rolled back and the failure is visible in `journalctl --user -u podman-auto-update`)

### Requirement: Image references follow a uniform, safe tag policy
Every Quadlet image reference SHALL specify an explicit tag, SHALL pull through the homelab Zot registry unless it is a documented public bootstrap exception (Zot, Blocky DNS, bootstrap Caddy), and stateful databases SHALL be pinned to a major version tag rather than `latest`.

#### Scenario: Stateful database does not auto-jump major versions
- **WHEN** `podman auto-update` runs on `de-fsn1-sec`
- **THEN** PostgreSQL only receives minor/patch updates within its pinned major tag (`postgres:19`)

#### Scenario: No direct Docker Hub pulls remain
- **WHEN** a repository-wide check scans `ansible/playbooks/` for `docker.io/` image references
- **THEN** zero matches remain outside documented bootstrap exceptions

### Requirement: Homelab-built images are rebuilt on a schedule
`caddy-bmc`, `code-server-bmc`, and `ansible-woodpecker` SHALL be rebuilt and pushed to Zot on a recurring Woodpecker CI schedule so upstream base-image security fixes propagate through `AutoUpdate=registry`.

#### Scenario: Base image CVE fix propagates
- **WHEN** the upstream base image of a homelab-built image publishes a fix
- **THEN** the next scheduled build pushes a new digest to Zot and consuming containers update in their next auto-update run

### Requirement: Auto-update state is enforced and verified natively by Ansible
Ansible `tasks/verify.yml` in `roles/podman/` and `roles/quadlet_service/` SHALL verify timer state, schedule drop-in presence, and `AutoUpdate=` declarations natively on every apply (`tags: [verify]`, not check mode), without relying on operator-facing scripts in `scripts/`.

#### Scenario: Operator verifies the fleet
- **WHEN** `ansible-playbook ansible/playbooks/base.yml --tags verify` or the affected service playbook(s) with `--tags verify` run
- **THEN** Ansible fails any container whose `podman-auto-update.timer` is inactive/disabled, whose schedule drop-in is missing, or whose Quadlet unit omits `AutoUpdate=`
