# wireguard-underlay Specification

## Purpose

Provides a single encrypted, Ansible-managed host-level WireGuard hub-and-spoke underlay that connects homelab hypervisors and future nodes reliably across residential NAT, ready to carry OVS/OVN Geneve tunnels without disrupting existing networks or out-of-band management.

## Requirements

### Requirement: Encrypted hub-and-spoke underlay connectivity
The system SHALL establish a single encrypted host-level WireGuard hub-and-spoke overlay network where the hub (`de-fsn1-hv-01`, public IP `46.224.174.85`) accepts inbound connections from NATed spokes (`co-axm1-hv-01` and future nodes) and routes peer-to-peer traffic across the dedicated underlay subnet (`10.250.0.0/24`).

#### Scenario: Spoke establishes encrypted tunnel to hub
- **WHEN** the WireGuard underlay configuration is applied to the hub and a spoke behind residential NAT
- **THEN** the spoke initiates an encrypted handshake to the hub endpoint and both hosts can reach each other over their assigned `10.250.0.0/24` underlay addresses

#### Scenario: Onboarding a new node declaratively
- **WHEN** a new host is added to the `wireguard_underlay` inventory group with its non-secret `host_vars/<host>/vars.yml` and encrypted `host_vars/<host>/vault.yml`
- **THEN** re-running the underlay playbook configures the new node as a spoke and registers it as a peer on the hub without manual per-host edits to templates or playbooks

#### Scenario: Spoke-to-spoke routing via hub
- **WHEN** two spokes are connected to the hub over the underlay subnet
- **THEN** traffic between their underlay addresses forwards through the hub rather than being dropped by kernel forwarding or strict reverse-path filtering

### Requirement: NAT traversal and tunnel reliability
The underlay SHALL maintain stable connectivity across residential NAT and stateful firewalls and SHALL enforce MTU sizing suitable for downstream OVN/Geneve encapsulation without silent packet loss or fragmentation.

#### Scenario: Persistent keepalive on NATed spokes
- **WHEN** a node is configured with the spoke role (no public IP)
- **THEN** its peer configuration targeting the hub includes `PersistentKeepalive = 25` to keep NAT mappings and firewall state open

#### Scenario: Explicit MTU without fragmentation
- **WHEN** the WireGuard underlay interface is brought up
- **THEN** the interface enforces an explicit MTU of `1420` (configurable per environment if the physical path is below `1500`, e.g., PPPoE `1492`) so full-size underlay packets pass with Don't Fragment (`DF`) set

#### Scenario: Hub forwarding and loose reverse-path filtering
- **WHEN** the underlay configuration is applied to a node acting as hub
- **THEN** IPv4 forwarding is enabled and reverse-path filtering is set to loose mode (`2`) for `wg-ovn` so routed spoke-to-spoke packets are not silently dropped

### Requirement: Secret protection via Ansible Vault
Private keys and optional preshared keys SHALL never be stored in plaintext in the repository or exposed in Ansible logs.

#### Scenario: Split host variables and encrypted secrets
- **WHEN** WireGuard node configuration is stored in the repository
- **THEN** non-secret fields (role, underlay IP, endpoint, public key) reside in `host_vars/<host>/vars.yml`, while private keys and optional preshared keys reside in Ansible Vault-encrypted `host_vars/<host>/vault.yml`

#### Scenario: Secret redaction and strict permissions
- **WHEN** the playbook renders the WireGuard interface configuration onto a host
- **THEN** the rendered config file has owner `root:root` and mode `0600`, and the templating task suppresses secret output (`no_log: true`)

#### Scenario: Fail fast on missing keys
- **WHEN** the playbook runs for a host missing its required WireGuard private key or peer public key
- **THEN** the role fails before writing an incomplete configuration or disrupting an active tunnel

### Requirement: Safe coexistence and out-of-band preservation
The WireGuard underlay SHALL operate strictly alongside existing homelab networks without taking over default routes, conflicting with legacy services, or breaking direct hypervisor management access.

#### Scenario: Non-conflicting UDP port and subnet
- **WHEN** the underlay is deployed on `de-fsn1-hv-01` and `co-axm1-hv-01`
- **THEN** it binds UDP port `51830` (avoiding the existing `vpn-gateway` Incus proxy devices on `0.0.0.0:51820-51823`) and uses `10.250.0.0/24` (non-overlapping with `10.0.0.0/21`–`10.0.8.0/24`, `10.0.251.0/24`–`10.0.254.0/24`, and `192.168.8.0/24`)

#### Scenario: Scoped routing preserves default and management paths
- **WHEN** the WireGuard interface is active on any node
- **THEN** `AllowedIPs` covers only the underlay subnet / peer `/32` addresses (never `0.0.0.0/0`), keeping direct hypervisor SSH and Incus API paths unchanged
