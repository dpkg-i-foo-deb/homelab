# Proposal: Investigate & Fix Termix OIDC Authentication Failure

## Why

Termix (`https://termix.baremetalcloud.org`, running on `de-fsn1-remote` at `10.0.251.10`) stopped authenticating users via Keycloak OIDC (`https://auth.baremetalcloud.org`, running on `de-fsn1-sec` at `10.0.254.10`), showing:

> `External sign-in failed: OIDC authentication failed`

Because Termix is the primary remote SSH management console across the homelab, restoring reliable OIDC sign-in takes priority over continuing `zot-registry-overhaul` (paused cleanly on `feat/zot-registry-overhaul`).

## Observed Context (Read-Only Inspection)

- **`de-fsn1` hairpin timeout already observed:** During the Keycloak readiness fix (`19c1c99` / `c6da78a`), `de-fsn1-sec` (`10.0.254.10`) timed out connecting to `https://auth.baremetalcloud.org` (`46.224.174.85:443`) — the Hetzner hypervisor's own public IP forward on `ovn-uplink`.
- **Same risk applies to Termix's backend:** `de-fsn1-remote` (`10.0.251.10`) performs server-to-server OIDC discovery and authorization-code token exchange against the issuer URL (`https://auth.baremetalcloud.org/realms/...`). If `de-fsn1` containers cannot hairpin through `46.224.174.85:443`, token exchange fails immediately.
- **Unverified secondary causes to rule out in Phase 0:**
  - `security.yml` recently ran against `de-fsn1-sec` and reconciled the `remote_ssh_client` Keycloak client (`redirect_uris`, `protocol_mappers`, `secret`).
  - `reverse_proxy.yml` recently updated `Caddyfile.vps.j2` (`admin 127.0.0.1:2019`) and trailing newlines across `.caddy.j2` files; `keycloak.caddy.j2` routes through Coraza WAF (`waf/rules/keycloak.conf`).
  - `remote.yml` only sets `PORT: '8080'`; Termix's OIDC configuration is stored imperatively in the `termix_data` volume rather than declaratively in Ansible.

## What Changes

1. **Diagnose live root cause** by inspecting Termix logs, Keycloak logs, Caddy WAF/access logs, and direct curl reachability from `de-fsn1-remote` → `https://auth.baremetalcloud.org` vs internal `http://10.0.254.10:8081`.
2. **Fix the verified root cause declaratively** so containers on `de-fsn1` (including Termix and any future OIDC relying parties) reliably reach `auth.baremetalcloud.org` (or internal Keycloak / split-horizon DNS / OVN routing) without hairpin failures — without breaking external browser OIDC issuer matching (`KC_HOSTNAME_URL`).
3. **Add read-only Ansible verification assertions** (`tags: [verify]`, `when: not ansible_check_mode`) in the owning role/playbook confirming Termix's backend can reach the Keycloak OIDC discovery endpoint and Termix serves HTTP `200`.
4. **Prevent regressions** by documenting the fix and updating `README.md` Mermaid diagram(s) / tables if DNS, routing, or Caddy config changes.

## Impact

- **Affected hosts/services:** `de-fsn1-remote` (Termix), `de-fsn1-sec` (Keycloak), `de-fsn1-proxy` (Caddy), and `dns-hetzner` / Blocky split-horizon DNS if DNS resolution is part of the chosen fix.
- **Paused change:** `openspec/changes/zot-registry-overhaul` remains paused until Termix OIDC is verified healthy.
- **Non-goals:** Do not modify Zot HA configs, do not disable TLS verification, and do not break out-of-band hypervisor access (`46.224.174.85`).
