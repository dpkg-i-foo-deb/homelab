# Delta Spec: Termix OIDC Authentication

## ADDED Requirements

### Requirement: Reliable Termix-to-Keycloak OIDC Reachability
Termix (`de-fsn1-remote`) SHALL be able to perform server-to-server OIDC discovery, JWKS retrieval, and authorization-code token exchange against Keycloak (`de-fsn1-sec`) without failing on public-IP hairpin NAT timeouts, while preserving browser-facing HTTPS redirects and issuer URL matching (`https://auth.baremetalcloud.org`).

#### Scenario: User logs into Termix via Keycloak OIDC
- **WHEN** a user visits `https://termix.baremetalcloud.org` and completes authentication at `https://auth.baremetalcloud.org`
- **THEN** Termix successfully exchanges the authorization code with Keycloak and establishes an authenticated session without displaying `OIDC authentication failed`.

#### Scenario: Automated verification catches OIDC connectivity regressions
- **WHEN** `ansible/playbooks/remote.yml` runs without `--skip-tags verify` (and not in check mode)
- **THEN** a read-only verification task confirms `de-fsn1-remote` can reach Keycloak's OIDC discovery endpoint (`HTTP 200`) and that Termix is healthy on `http://127.0.0.1:8080`.

### Requirement: Consistent Keycloak Client and Proxy Configuration
The Termix Keycloak client in `ansible/playbooks/security.yml` and the Caddy reverse-proxy configurations for `termix.baremetalcloud.org` and `auth.baremetalcloud.org` SHALL allow standard OIDC callback and token-exchange requests without Coraza WAF false positives or redirect URI mismatches.

#### Scenario: Token endpoint request passes through proxy or internal path
- **WHEN** Termix sends a token exchange or discovery request to Keycloak
- **THEN** the request succeeds with an expected OIDC response (`200` / valid JSON) rather than a `403` WAF block or network timeout.
