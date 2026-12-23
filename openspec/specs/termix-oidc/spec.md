# termix-oidc Specification

## Purpose

Ensure `de-fsn1` (`vps-hetzner`) workloads resolve internal homelab service hostnames via Blocky split-horizon DNS (`de-fsn1-dns-lab` at `10.0.254.5`) so server-to-server OIDC flows such as Termix-to-Keycloak succeed over OVN without hairpin NAT timeouts or `/etc/hosts` overrides.

## Requirements

### Requirement: Blocky DNS Deployed on `de-fsn1` (`de-fsn1-dns-lab`)
A Blocky DNS server compliant with the homelab naming schema (`de-fsn1-dns-lab`, existing Incus instance `dns-hetzner` at `10.0.254.5`) SHALL be managed by `ansible/playbooks/dns.yml` and serve split-horizon DNS answers for `de-fsn1` services pointing to `de-fsn1-proxy` (`10.0.253.10`).

#### Scenario: `de-fsn1-remote` resolves `auth.baremetalcloud.org` via Blocky
- **WHEN** `de-fsn1-remote` (`10.0.251.10`) queries DNS for `auth.baremetalcloud.org`
- **THEN** it receives `10.0.253.10` (`de-fsn1-proxy`) from `de-fsn1-dns-lab` (`10.0.254.5`), NOT the public IP `46.224.174.85`.

#### Scenario: `de-fsn1-dns-lab` avoids DNS recursion loops
- **WHEN** `de-fsn1-dns-lab` resides on `trusted` (which advertises `dns.nameservers = 10.0.254.5`)
- **THEN** `systemd-resolved` is disabled and `/etc/resolv.conf` uses literal upstream resolvers managed by `dns.yml`, preventing self-referential DNS loops.

### Requirement: Enforced Blocky DNS on `vps-hetzner` OVN Networks
All `vps-hetzner` OVN networks (`dmz`, `management`, `trusted`) SHALL set `dns.nameservers = "10.0.254.5"` in OpenTofu, matching `cube-server`'s enforcement of `10.0.2.5`.

#### Scenario: Containers on `de-fsn1` receive `10.0.254.5` via DHCP
- **WHEN** a container on `dmz`, `management`, or `trusted` acquires or renews a DHCP lease
- **THEN** its resolved DNS server is `10.0.254.5` (`de-fsn1-dns-lab`).

### Requirement: Reliable Termix-to-Keycloak OIDC Without Host Overrides
Termix (`de-fsn1-remote`) SHALL authenticate against `https://auth.baremetalcloud.org` over valid TLS using split-horizon Blocky DNS — with NO `/etc/hosts` or Quadlet `hosts:` overrides.

#### Scenario: User logs into Termix via Keycloak OIDC
- **WHEN** a user visits `https://termix.baremetalcloud.org` and signs in at `https://auth.baremetalcloud.org`
- **THEN** Termix exchanges the authorization code with Keycloak over OVN (`10.0.253.10:443`) with valid TLS and establishes an authenticated session.
