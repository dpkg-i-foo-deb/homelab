# rescue-wireguard-vpn Specification

## Purpose

Provides an encrypted, Ansible-managed host-level WireGuard rescue VPN (`wg-rescue`, `10.255.0.0/24`, UDP `51820`) isolated from `wg-ovn`, enabling direct SSH access to both hypervisors from roaming operator devices without depending on reverse proxies, OVN, or `wg-ovn`.

## Requirements

### Requirement: Independent rescue WireGuard hub-and-spoke VPN
The system SHALL provide an encrypted, Ansible-managed host-level WireGuard rescue VPN (`wg-rescue`, subnet `10.255.0.0/24`, UDP `51820`) that is strictly isolated from `wg-ovn` (`51830/udp`, `10.250.0.0/24`) and connects roaming operator clients (starting at `10.255.0.100/24`, leaving `.1–.99` for infrastructure hosts) to both `de-fsn1-hv-01` (hub, `10.255.0.1/24`) and `co-axm1-hv-01` (spoke, `10.255.0.2/24`) without depending on reverse proxies, OVN, or `wg-ovn`.

#### Scenario: Roaming client reaches both hypervisors via SSH
- **WHEN** the Android tablet (`10.255.0.100/24`) enables its `wg-rescue` tunnel off-LAN (e.g., cellular)
- **THEN** it completes a WireGuard handshake with `46.224.174.85:51820` and can SSH directly to `10.255.0.1` (`de-fsn1-hv-01`) and `10.255.0.2` (`co-axm1-hv-01`)

#### Scenario: Scoped routing preserves normal traffic and out-of-band access
- **WHEN** `wg-rescue` is active on any hypervisor or client
- **THEN** `AllowedIPs` covers only `10.255.0.0/24` (spokes) or `<peer_ip>/32` (hub), never `0.0.0.0/0`, leaving default routes and direct management access untouched

#### Scenario: No plaintext private keys in repository
- **WHEN** `wg-rescue` configuration is stored in Git
- **THEN** hypervisor private keys reside in Ansible Vault (`host_vars/<host>/vault.yml`), client keypairs are generated on-device (only public keys committed), rendered configs are `root:root` `0600`, and templating tasks use `no_log: true`

#### Scenario: Non-conflicting UDP port and subnet
- **WHEN** `wg-rescue` is deployed on `de-fsn1-hv-01` and `co-axm1-hv-01`
- **THEN** it binds UDP `51820` (reclaimed from the retired `vpn-gateway`, not colliding with `wg-ovn` `51830/udp`) and `ovn_forbidden_ports` includes `51820`
