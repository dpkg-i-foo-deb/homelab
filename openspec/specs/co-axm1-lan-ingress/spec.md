# co-axm1-lan-ingress Specification

## Purpose

Restores home LAN HTTP/HTTPS access (`80`/`443` TCP and UDP) to `co-axm1-proxy` (Caddy at `10.0.5.10`) across isolated OVN networks using chained native `incus_network_forward` resources (zero custom `nftables`), paired with split-horizon Blocky DNS resolution that preserves direct internal OVN peering and `registry:5000` pulls for `co-axm1` containers.

## Requirements

### Requirement: Chained native Incus forwards expose co-axm1 Caddy on 192.168.8.10
`co-axm1` SHALL expose HTTP and HTTPS (`80/tcp`, `80/udp`, `443/tcp`, `443/udp`) from hypervisor LAN address `192.168.8.10` to `co-axm1-proxy` (`10.0.5.10`) using chained native `incus_network_forward` resources with zero manual `nftables` rules and zero `type = "proxy"` devices.

#### Scenario: Existing 192.168.8.10 forward carries both DNS and HTTP/HTTPS ports without disruption
- **WHEN** `infra/environments/cube-server/ovn.tofu` is applied on `co-axm1`
- **THEN** `incus_network_forward.ovn_uplink_dns_home` (the single forward object for `(ovn-uplink, 192.168.8.10)`) retains `53/tcp` and `53/udp` → `10.240.0.240:53` and adds `80/tcp`, `80/udp`, `443/tcp`, and `443/udp` → `10.240.0.242` (matching `listen_port` and `target_port`), with `depends_on` referencing both `dns_home` and `reverse_proxy_lan`

#### Scenario: Inner OVN forward terminates on co-axm1-proxy at an unused uplink range IP
- **WHEN** `incus_network_forward.reverse_proxy_lan` is created on `reverse_proxy`
- **THEN** it binds `listen_address = "10.240.0.242"` (within `10.240.0.10-10.240.0.250` and distinct from `10.240.0.240`) and forwards `80/tcp`, `80/udp`, `443/tcp`, and `443/udp` to `10.0.5.10`, leaving out-of-band SSH (`22`) and Incus API (`8443`) untouched

#### Scenario: Pre-flight confirms ports 80 and 443 are free on co-axm1-hv-01
- **WHEN** operators inspect host listeners prior to applying OpenTofu
- **THEN** neither TCP nor UDP ports `80` or `443` are bound on `co-axm1-hv-01` (`192.168.8.10`), and no `infra/` or `ansible/` definition claims those host ports

### Requirement: Split-horizon Blocky DNS targets hypervisor for LAN/VPN and Caddy for OVN containers
Blocky's `customDNS.mapping` template SHALL resolve the five `co-axm1` service hostnames (`registry`, `personal.code`, `music`, `photos`, `metrics` under `{{ internet_host }}`) to a per-host inventory variable (`blocky_reverse_proxy_target`) rather than hardcoding `co-axm1-proxy`.

#### Scenario: dns-home and dns-vpn resolve local services to 192.168.8.10
- **WHEN** `ansible/playbooks/dns.yml` converges on `co-axm1-dns-home` (`10.0.2.2`) and `co-axm1-dns-vpn` (`10.0.2.4`)
- **THEN** all five `customDNS.mapping` entries in `/var/blocky/config.yml` point to `192.168.8.10` (`hostvars['co-axm1-hv-01']['ansible_host']`), and querying `@192.168.8.10` or `@10.0.2.4` returns `192.168.8.10`

#### Scenario: dns-lab retains 10.0.5.10 for internal OVN workloads and registry:5000 pulls
- **WHEN** `ansible/playbooks/dns.yml` converges on `co-axm1-dns-lab` (`10.0.2.5`)
- **THEN** all five `customDNS.mapping` entries in `/var/blocky/config.yml` remain `10.0.5.10` (`hostvars['co-axm1-proxy']['ansible_host']`), preserving direct local OVN peering and `registry.baremetalcloud.org:5000` image pulls without exposing port `5000` on `192.168.8.10`

#### Scenario: Blocky configuration updates take effect automatically
- **WHEN** `/var/blocky/config.yml` changes during an `ansible/playbooks/dns.yml` run
- **THEN** the `blocky` service restarts cleanly so live DNS responses immediately reflect the updated mapping (without requiring manual container restarts)

### Requirement: End-to-end LAN ingress, DNS continuity, and internal registry verification
After OpenTofu and Ansible converge, home LAN HTTP/HTTPS access, home DNS forwarding, and internal OVN container registry access SHALL all pass read-only verification.

#### Scenario: All three paths respond accurately after convergence
- **WHEN** post-apply verification runs from `co-axm1-hv-01`, `co-axm1-bastion`, and a home LAN client
- **THEN** `incus network forward show ovn-uplink 192.168.8.10` lists all `6` ports (`53`/`80`/`443` TCP+UDP), `dig` confirms `192.168.8.10` from `dns-home`/`dns-vpn` and `10.0.5.10` from `dns-lab`, external domain resolution via `@192.168.8.10` stays working, HTTPS requests to a `co-axm1` Caddy hostname via `192.168.8.10` succeed, and `co-axm1` containers continue reaching `registry.baremetalcloud.org:5000`
