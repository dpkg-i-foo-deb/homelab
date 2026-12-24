# Design: Hetzner Blocky DNS (`de-fsn1-dns-lab`) & DNS Enforcement

## Confirmed Root Cause

Live testing (`0.1`–`0.4`) proved **H1** (OVN-uplink hairpin NAT timeout):
- `de-fsn1-remote` (`10.0.251.10`) resolved `auth.baremetalcloud.org` → `46.224.174.85` and timed out on `:443`.
- Via `dmz` Caddy (`--resolve auth.baremetalcloud.org:443:10.0.253.10`), it returned **`HTTP 200`** with valid Let's Encrypt TLS.
- Termix logged `OIDC callback failed: fetch failed [op:plugin:sso]` 10s after every `sso/callback`.
- **Rejected approach:** `/etc/hosts` + Quadlet `hosts:` override in `remote.yml` was rejected and reverted.

## Architecture (Mirroring `co-axm1` / `cube-server`)

| Aspect | `co-axm1` (`cube-server`) | `de-fsn1` (`vps-hetzner`) |
| --- | --- | --- |
| Inventory hostname | `co-axm1-dns-lab` | `de-fsn1-dns-lab` |
| Incus instance name | `dns-homelab` | `dns-hetzner` *(existing in OpenTofu — zero reinstall)* |
| IP address | `10.0.2.5` (`dns`) | `10.0.254.5` (`trusted`) |
| `blocky_reverse_proxy_target` | `10.0.5.10` (`co-axm1-proxy`) | `10.0.253.10` (`de-fsn1-proxy`) |
| Enforced on networks | `dmz`, `management`, `monitoring`, `torrent`, `trusted`, `untrusted` | `dmz`, `management`, `trusted` |
| Upstream resolvers on DNS node | Static `/etc/resolv.conf` (`systemd-resolved` disabled) | Static `/etc/resolv.conf` (`systemd-resolved` disabled) |

## Split-Horizon Mappings (`templates/blocky/config.yml.j2`)

Currently `config.yml.j2` only maps the 5 `co-axm1` services (`registry`, `code_personal`, `music`, `photos`, `metrics`). Extend it cleanly with a site-aware mapping:
- On **`de-fsn1-dns-lab`**:
  - `auth.baremetalcloud.org` → `10.0.253.10`
  - `termix.baremetalcloud.org` → `10.0.253.10`
  - `{{ password_mgr_host }}.baremetalcloud.org` → `10.0.253.10`
  - `{{ notes_host }}.baremetalcloud.org` → `10.0.253.10`
  - `{{ vpn_host }}.baremetalcloud.org` → `10.0.253.10`
  - `{{ registry_host }}.baremetalcloud.org` → `10.0.253.10`
- Keep all existing `co-axm1-dns-{home,vpn,lab}` mappings unchanged (using `blocky_reverse_proxy_target`).

*(Implementation note: gate `de-fsn1` mappings cleanly on a `blocky_site_mappings` dict or `blocky_reverse_proxy_target` in `host_vars/de-fsn1-dns-lab/vars.yml` so `co-axm1` Blocky configs never change unexpectedly.)*

## Rollout Order (Zero Outage)

1. Enroll `de-fsn1-dns-lab` in `hosts.yaml` and create `host_vars/de-fsn1-dns-lab/vars.yml`.
2. Run `base.yml --limit de-fsn1-dns-lab` (so `podman`, `systemd-container`, and persistent `auth.json` are installed first!).
3. Run `dns.yml --limit de-fsn1-dns-lab` (stops `systemd-resolved`, writes static `/etc/resolv.conf`, starts Blocky on `10.0.254.5:53`).
4. Verify `dig +short @10.0.254.5 auth.baremetalcloud.org` returns **`10.0.253.10`** and `dig +short @10.0.254.5 cloudflare.com` resolves externally.
5. Apply OpenTofu (`infra/environments/vps-hetzner`) adding `"dns.nameservers" = "10.0.254.5"` to `dmz`, `management`, and `trusted`.
6. Renew DHCP / flush `systemd-resolved` caches across `de-fsn1` containers (`dns.yml` already flushes caches across `all:!dns_servers`).
7. Run `remote.yml --tags verify` and confirm interactive Termix OIDC login works.

## Risks & Mitigations

- **Self-DNS loop on `dns-hetzner`:** Because `dns-hetzner` sits on `trusted`, once `trusted` advertises `10.0.254.5`, DHCP would point `dns-hetzner` at itself **if** `systemd-resolved` were running. Running `dns.yml` **before** `tofu apply` guarantees `systemd-resolved` is already stopped/disabled and `/etc/resolv.conf` is a static file pointing to literal external IPs.
- **No `dns-hetzner` rename now:** Keeping the Incus instance name `dns-hetzner` avoids destroying/recreating a running container during an outage fix; Ansible hostname is `de-fsn1-dns-lab` (following the exact `co-axm1-dns-lab` ↔ `dns-homelab` pattern).
