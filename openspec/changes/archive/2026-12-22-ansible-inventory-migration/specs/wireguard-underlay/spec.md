# Spec Delta

## MODIFIED Requirements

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

### Requirement: Safe coexistence and out-of-band preservation
The WireGuard underlay SHALL operate strictly alongside existing homelab networks without taking over default routes, conflicting with legacy services, or breaking direct hypervisor management access.

#### Scenario: Non-conflicting UDP port and subnet
- **WHEN** the underlay is deployed on `de-fsn1-hv-01` and `co-axm1-hv-01`
- **THEN** it binds UDP port `51830` (avoiding the existing `vpn-gateway` Incus proxy devices on `0.0.0.0:51820-51823`) and uses `10.250.0.0/24` (non-overlapping with `10.0.0.0/21`–`10.0.8.0/24`, `10.0.251.0/24`–`10.0.254.0/24`, and `192.168.8.0/24`)

#### Scenario: Scoped routing preserves default and management paths
- **WHEN** the WireGuard interface is active on any node
- **THEN** `AllowedIPs` covers only the underlay subnet / peer `/32` addresses (never `0.0.0.0/0`), keeping direct hypervisor SSH and Incus API paths unchanged
