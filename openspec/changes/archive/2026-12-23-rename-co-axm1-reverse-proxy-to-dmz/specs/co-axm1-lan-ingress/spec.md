# Spec Delta

## MODIFIED Requirements

### Requirement: Chained native Incus forwards expose co-axm1 Caddy on 192.168.8.10
`co-axm1` SHALL expose HTTP and HTTPS (`80/tcp`, `80/udp`, `443/tcp`, `443/udp`) from hypervisor LAN address `192.168.8.10` to `co-axm1-proxy` (`10.0.5.10`) using chained native `incus_network_forward` resources with zero manual `nftables` rules and zero `type = "proxy"` devices.

#### Scenario: Existing 192.168.8.10 forward carries both DNS and HTTP/HTTPS ports without disruption
- **WHEN** `infra/environments/cube-server/ovn.tofu` is applied on `co-axm1`
- **THEN** `incus_network_forward.ovn_uplink_dns_home` (the single forward object for `(ovn-uplink, 192.168.8.10)`) retains `53/tcp` and `53/udp` → `10.240.0.240:53` and `80/tcp`, `80/udp`, `443/tcp`, and `443/udp` → `10.240.0.242` (matching `listen_port` and `target_port`), with `depends_on` referencing both `dns_home` and `dmz_lan`

#### Scenario: Inner OVN forward terminates on co-axm1-proxy at an unused uplink range IP
- **WHEN** `incus_network_forward.dmz_lan` is created on `dmz`
- **THEN** it binds `listen_address = "10.240.0.242"` (within `10.240.0.10-10.240.0.250` and distinct from `10.240.0.240`) and forwards `80/tcp`, `80/udp`, `443/tcp`, and `443/udp` to `10.0.5.10`, leaving out-of-band SSH (`22`) and Incus API (`8443`) untouched

#### Scenario: Pre-flight confirms ports 80 and 443 are free on co-axm1-hv-01
- **WHEN** operators inspect host listeners prior to applying OpenTofu
- **THEN** neither TCP nor UDP ports `80` or `443` are bound on `co-axm1-hv-01` (`192.168.8.10`), and no `infra/` or `ansible/` definition claims those host ports
