# quadlet-logging Specification

## Purpose

Ensure every managed Debian 13 Incus container stores `systemd-journald` logs exclusively in RAM (`/var/log/journal` mounted on `tmpfs:`, zero NVMe writes) while enabling native `SplitMode=uid` so non-root `journalctl --user` works reliably for Quadlet services.

## Requirements

### Requirement: RAM-Only Journal Storage Protecting Host NVMe
System containers SHALL store `systemd-journald` logs exclusively in RAM by mounting `/var/log/journal` as a `tmpfs:` Incus disk device (zero persistent journal writes to host NVMe storage), capped by `SystemMaxUse=` (e.g., `100M` or `50M` on small containers).

#### Scenario: Container writes journal logs without touching NVMe
- **WHEN** a managed container runs and logs Quadlet output
- **THEN** `findmnt -no FSTYPE /var/log/journal` reports `tmpfs` and journal usage never exceeds `SystemMaxUse=`.

### Requirement: Non-Root `journalctl --user` Access via Native `SplitMode=uid`
Every managed system container SHALL run `systemd-journald` with `Storage=persistent` and `SplitMode=uid` (backed by `/var/log/journal` on `tmpfs:`) so `container_user` (`bmc`) can read its own Quadlet service logs via `journalctl --user -u <unit>` without requiring `root`, `sudo`, or non-standard flags.

#### Scenario: Operator checks Zot or Blocky logs as `bmc`
- **WHEN** `bmc` runs `journalctl --user -u zot` (or `blocky`) inside a newly provisioned or existing container
- **THEN** `journalctl` reads `/var/log/journal/<machine-id>/user-<uid>.journal` and returns the service's entries instead of `No journal files were found`.

### Requirement: Declarative `journald` Config & Explicit Quadlet Log Driver
`systemd-journald` drop-in configuration (`/etc/systemd/journald.conf.d/10-homelab.conf`) and `systemd-journal` group membership SHALL be owned by `roles/base/`, mirrored in both sites' `cloud-init/generic.yml.tftpl`, and `roles/quadlet_service` SHALL explicitly set `log_driver: journald`.
