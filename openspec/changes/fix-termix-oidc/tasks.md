# Tasks

> **Planning boundary:** Do not edit production code until this proposal is reviewed and the user asks to apply it. Keep `openspec/changes/zot-registry-overhaul` paused until Termix OIDC is healthy.

## 0. Live Root-Cause Investigation (Read-Only)

- [x] 0.1 Check reachability from `remote` (`de-fsn1-remote`, `10.0.251.10`) to `https://auth.baremetalcloud.org/realms/master/.well-known/openid-configuration` vs `https://auth.baremetalcloud.org` resolved to `10.0.253.10` (`--resolve`) vs internal `http://10.0.254.10:8081` *(CONFIRMED H1: public `46.224.174.85` timed out; `--resolve 10.0.253.10` returned `200`; direct `10.0.254.10:8081` returned `200`)*.
- [x] 0.2 Inspect Termix container logs (`journalctl --user -u termix -n 80 --no-pager`) on `de-fsn1-remote` for the exact OIDC error *(`OIDC callback failed: fetch failed [op:plugin:sso]` 10s after every `sso/callback`)*.
- [x] 0.3 Inspect Keycloak container logs (`journalctl --user -u keycloak -n 80 --no-pager`) on `de-fsn1-sec` for matching `LOGIN_ERROR` / token-exchange errors *(no Termix client errors — backend token call never arrived)*.
- [x] 0.4 Inspect `/var/log/caddy/keycloak.log` and `/var/log/caddy/termix.log` on `de-fsn1-proxy` (`reverse-proxy`) *(browser auth redirects succeeded `302`; `--resolve 10.0.253.10` returned `200` from `10.0.251.10`)*.

## 1. Implement Permanent Declarative Fix

- [x] 1.1 Apply the minimal declarative fix matching the verified root cause from Section 0 *(H1 confirmed: `/etc/hosts` + Quadlet `hosts:`/`etc_hosts` mapping `auth.baremetalcloud.org` → `10.0.253.10` in `ansible/playbooks/remote.yml`)*.
- [x] 1.2 Ensure no plaintext secrets, disabled TLS verification, or manual-only hotfixes remain.

## 2. Verification & Regression Prevention

- [x] 2.1 Add read-only `tags: [verify]` assertions (`when: not ansible_check_mode`) in `ansible/playbooks/remote.yml` confirming `de-fsn1-remote` reaches `https://auth.baremetalcloud.org/realms/{{ homelab_realm }}/.well-known/openid-configuration` (`HTTP 200`) and Termix responds locally on `http://127.0.0.1:8080`.
- [ ] 2.2 Run `ansible-lint --offline ansible/playbooks/` and `ansible-playbook --syntax-check` on touched playbooks, then apply and verify `--tags verify` passes.
- [ ] 2.3 Confirm interactive OIDC login works end-to-end at `https://termix.baremetalcloud.org`.

## 3. Living Documentation & Archive

- [ ] 3.1 Update affected `README.md` Mermaid diagram(s) and reference tables if DNS, routing, or Caddy proxy architecture changed.
- [ ] 3.2 Sync `openspec/specs/termix-oidc/spec.md`, archive `fix-termix-oidc`, and resume `openspec/changes/zot-registry-overhaul`.
