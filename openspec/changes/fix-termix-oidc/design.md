# Design: Termix OIDC Investigation & Permanent Fix

## Primary Hypothesis & Alternative Causes

| # | Hypothesis | Evidence Supporting Investigation | How to Verify Live |
| --- | --- | --- | --- |
| **H1 (Most Likely)** | **OVN-uplink hairpin timeout on `de-fsn1`:** `de-fsn1-remote` (`10.0.251.10`) resolves `auth.baremetalcloud.org` to `46.224.174.85` and times out reaching the hypervisor's own `ovn-uplink` forward (`:443`). | Exact same `<urlopen error timed out>` symptom just occurred on `de-fsn1-sec` (`10.0.254.10`) during `security.yml` (`c6da78a`). | `incus exec remote -- curl -v --max-time 5 https://auth.baremetalcloud.org/realms/master/.well-known/openid-configuration` vs `http://10.0.254.10:8081/...` |
| **H2** | **Keycloak client / realm drift:** Recent `security.yml` run modified `remote_ssh_client` (`redirect_uris`, `protocol_mappers`, `secret`, or `full_scope_allowed: false`). | `security.yml` ran on `de-fsn1-sec` immediately before the failure report. | Check Keycloak user-unit logs on `de-fsn1-sec` for `LOGIN_ERROR` / `invalid_redirect_uri` / `invalid_client_credentials` / `unauthorized_client`. |
| **H3** | **Coraza WAF / Caddy regression:** `reverse_proxy.yml` reloaded Caddy (`0c65e14`); `keycloak.caddy.j2` passes `/realms/*/token` through Coraza WAF. | `reverse_proxy.yml` ran right before the report. | Check `/var/log/caddy/keycloak.log` and `/var/log/caddy/termix.log` on `de-fsn1-proxy` for `403` / `502` / `504`. |
| **H4** | **Termix container/DB state:** Termix restarted or auto-updated and lost/changed OIDC settings inside `termix_data`. | `remote.yml` does not pass OIDC env vars declaratively. | Check Termix container logs (`journalctl --user -u termix`) on `de-fsn1-remote`. |

## Candidate Permanent Fixes (Select Based on Phase 0 Findings)

### If H1 is confirmed (hairpin timeout on `de-fsn1`)
1. **Preferred long-term fix (systemic, fixes ALL `de-fsn1` containers):** Add split-horizon DNS or OVN/Caddy internal resolution so `de-fsn1` containers reach `*.baremetalcloud.org` on `de-fsn1-proxy`'s internal OVN IP (`10.0.253.10:443`) instead of hairpinning through `46.224.174.85:443` — keeping `https://auth.baremetalcloud.org` TLS, issuer strings, and browser redirects identical everywhere.
2. **Minimal immediate fix (if split-horizon `dns-hetzner` isn't enrolled yet):** Check whether `remote_ssh` can reach `10.0.253.10:443` (Caddy on `dmz`) via `extra_hosts` / `/etc/hosts` override managed declaratively in `remote.yml` (or `de-fsn1` `group_vars`) pointing `auth.baremetalcloud.org` → `10.0.253.10` (`dmz` Caddy), **without** altering `KC_HOSTNAME_URL` or disabling TLS verification. *(Note: `10.0.253.10` serves the exact valid Let's Encrypt certificate for `auth.baremetalcloud.org`!)*
   - Also check whether `management` (`10.0.251.0/24`) is already peered with `dmz` (`10.0.253.0/24`) on `de-fsn1` (it is — Termix reaches everything!).

### If H2 / H3 / H4 is confirmed
- **H2:** Align `remote_ssh_client` in `ansible/playbooks/security.yml` (e.g., exact callback `redirect_uris`, client secret match, or required `protocol_mappers`).
- **H3:** Add narrow, rule-ID-scoped Coraza exclusion in `ansible/playbooks/templates/caddy/waf/rules/keycloak.conf.j2` (never disable Coraza globally).
- **H4:** Document or declaratively manage Termix's OIDC config in `ansible/playbooks/remote.yml` (keeping secrets in Vault).

## Verification Strategy

- Add read-only `tags: [verify]` checks (`when: not ansible_check_mode`) in `ansible/playbooks/remote.yml` (or owning role):
  - `ansible.builtin.uri` confirming `de-fsn1-remote` gets `HTTP 200` from Keycloak's OIDC discovery endpoint (`https://auth.baremetalcloud.org/realms/{{ homelab_realm }}/.well-known/openid-configuration`).
  - `ansible.builtin.uri` confirming Termix responds cleanly on `http://127.0.0.1:8080`.
- Re-test interactive OIDC login at `https://termix.baremetalcloud.org`.
