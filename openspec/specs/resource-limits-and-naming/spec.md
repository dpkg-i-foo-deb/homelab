# resource-limits-and-naming Specification

## Purpose

Ensures both Incus hypervisors (`co-axm1-hv-01` and `de-fsn1-hv-01`) allocate container CPU, RAM, and `tmpfs:` limits strictly within physical capacity with safe hypervisor headroom, keeps `cloud-init` templates clean and Debian 13–compliant, isolates monitoring workloads onto dedicated `monitoring` OVN networks on both sites, and makes `co-axm1-mon` and `de-fsn1-mon` the first Incus system containers fully compliant with the homelab naming schema.

## Requirements

### Requirement: Total container RAM and tmpfs budgets stay safely below hypervisor capacity
Across each hypervisor, the sum of `limits.memory` across all managed `incus_instance` resources SHALL leave meaningful headroom for the hypervisor OS, OVS/OVN, WireGuard, Incus daemon, and kernel page cache — NEVER exceeding 100% of physical RAM. Every `source = "tmpfs:"` disk device SHALL specify an explicit `size=` cap because `tmpfs:` writes are not counted toward `limits.memory`.

#### Scenario: de-fsn1 (`4 CPUs / 7.6 GiB usable RAM`) eliminates memory overcommit
- **WHEN** `infra/environments/vps-hetzner/default/system-containers/*.tofu` are applied
- **THEN** total assigned `limits.memory` is ≤ `7.00 GiB` (down from `8.93 GiB`, leaving `~0.6–0.8 GiB` strict buffer on `7.6 GiB` physical RAM), every instance sets explicit `limits.cpu.allowance`, and every `tmpfs:` mount sets an explicit `size=`

#### Scenario: co-axm1 (`12 CPUs / 96 GiB RAM`) right-sizes idle containers and leaves headroom
- **WHEN** `infra/environments/cube-server/system-containers/*.tofu` are applied
- **THEN** total assigned `limits.memory` leaves generous headroom (≥ `30 GiB`) for host OS, OVN, page cache, and future Garage/observability workloads, and every `tmpfs:` mount sets an explicit `size=`

### Requirement: Monitoring containers use dedicated monitoring OVN networks and canonical names
Both sites SHALL isolate observability workloads on dedicated `monitoring` OVN networks (`co-axm1` `10.0.7.0/24` and `de-fsn1` `10.0.255.0/24`, peered via `ovn-ic`) so monitoring receives distinct OVN ACLs from `management`. Both Incus monitoring instances SHALL be destroyed and recreated using their canonical inventory hostnames (`co-axm1-mon` at `10.0.7.10` and `de-fsn1-mon` at `10.0.255.10`) with hyphenated storage volume names matching `<site>-<role>-<purpose>`.

#### Scenario: Incus instance name, OS hostname, and Ansible inventory match
- **WHEN** `tofu apply` recreates both monitoring instances and `base.yml` converges
- **THEN** `incus list` shows `co-axm1-mon` (`10.0.7.10`) on `co-axm1-hv-01` and `de-fsn1-mon` (`10.0.255.10`) on `de-fsn1-hv-01`, their OS hostnames match, and no `monitoring` instance remains

### Requirement: cloud-init templates follow Debian 13 and OpenSSH best practices
Both `infra/environments/{cube-server,vps-hetzner}/cloud-init/generic.yml.tftpl` templates SHALL use an `/etc/ssh/sshd_config.d/99-homelab.conf` drop-in (preserving Debian defaults), replace deprecated `ChallengeResponseAuthentication` with `KbdInteractiveAuthentication no`, install `systemd-container` and `unattended-upgrades`, keep `apt-daily.timer` and `apt-daily-upgrade.timer` enabled for automated security updates, keep `timezone: America/Bogota`, remove `telnet`, and configure required user groups (`sudo`, `adm`, `systemd-journal`) cleanly on first boot.

#### Scenario: Newly provisioned monitoring containers boot clean from updated cloud-init
- **WHEN** `co-axm1-mon` and `de-fsn1-mon` boot for the first time
- **THEN** `machinectl shell bmc@` works immediately, `apt-daily.timer` and `apt-daily-upgrade.timer` are enabled and active with `unattended-upgrades` installed, SSH preserves Debian's `sshd_config.d/*.conf` drop-in mechanism, and `/var/log/journal` starts cleanly in `Storage=persistent` + `SplitMode=uid` mode
