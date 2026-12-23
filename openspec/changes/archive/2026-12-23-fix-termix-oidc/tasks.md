# Tasks

> **Planning boundary:** Do not apply OpenTofu/Ansible DNS changes until this revised plan is reviewed and the user asks to apply it. Keep `openspec/changes/zot-registry-overhaul` paused until Termix OIDC is healthy.

## 0. Completed Investigation & Revert

- [x] 0.1 Confirm live root cause (**H1**: `de-fsn1-remote` resolved `auth.baremetalcloud.org` → `46.224.174.85`, timed out on hairpin NAT; `--resolve 10.0.253.10` returned `200`).
- [x] 0.2 Inspect Termix, Keycloak, and Caddy logs (`OIDC callback failed: fetch failed [op:plugin:sso]`).
- [x] 0.3 Revert rejected `/etc/hosts` + Quadlet `hosts:` workaround from `ansible/playbooks/remote.yml`.

## 1. Enroll & Configure `de-fsn1-dns-lab` (Blocky DNS on Hetzner)

- [x] 1.1 Add `de-fsn1-dns-lab` (`10.0.254.5`, existing OpenTofu instance `dns-hetzner`) to `dns_servers` and `site_de_fsn1` in `ansible/inventory/production/hosts.yaml`.
- [x] 1.2 Create `ansible/inventory/production/host_vars/de-fsn1-dns-lab/vars.yml` setting `blocky_reverse_proxy_target: "{{ hostvars['de-fsn1-proxy']['ansible_host'] }}"` and site-appropriate `blocky_custom_dns` entries (`auth`, `termix`, `vaultwarden`, `trilium`, `vpn`, `registry` → `10.0.253.10`).
- [x] 1.3 Update `ansible/playbooks/templates/blocky/config.yml.j2` to render site-scoped `customDNS.mapping` without altering existing `co-axm1` Blocky mappings.

## 2. Enforce Blocky DNS on `vps-hetzner` Networks (OpenTofu)

- [x] 2.1 Add `"dns.nameservers" = "10.0.254.5"` to `infra/environments/vps-hetzner/networks/dmz.tofu`, `management.tofu`, and `trusted.tofu` (matching `cube-server`'s `10.0.2.5`).
- [x] 2.2 Validate OpenTofu syntax (`tofu -chdir=infra/environments/vps-hetzner validate`).

## 3. Rollout & Verification

- [x] 3.1 On `bastion`, run `base.yml --limit de-fsn1-dns-lab` then `dns.yml --limit de-fsn1-dns-lab` **before** applying OpenTofu (ensures `systemd-resolved` is disabled and static `/etc/resolv.conf` is in place so `dns-hetzner` never loops on itself).
- [x] 3.2 Verify `dig +short @10.0.254.5 auth.baremetalcloud.org` returns `10.0.253.10` and external resolution works (`cloudflare.com`).
- [x] 3.3 Run `tofu -chdir=infra/environments/vps-hetzner plan` and `apply` to enforce `10.0.254.5` across `dmz`, `management`, and `trusted`.
- [x] 3.4 Renew DHCP leases / run `dns.yml` cache flush on `de-fsn1` containers so `remote` (`10.0.251.10`) resolves `auth.baremetalcloud.org` to `10.0.253.10`.
- [x] 3.5 Run `ansible-playbook ansible/playbooks/remote.yml --tags verify` and confirm interactive OIDC sign-in works at `https://termix.baremetalcloud.org`.

## 4. Living Documentation & Archive

- [x] 4.1 Update `README.md` Mermaid diagram(s) and inventory table (`de-fsn1-dns-lab`, enforced DNS `10.0.254.5`).
- [x] 4.2 Mark *Enforce Blocky DNS usage on `de-fsn1` instances* done in `openspec/ROADMAP.md`.
- [x] 4.3 Sync `openspec/specs/termix-oidc/spec.md`, archive `fix-termix-oidc`, and resume `openspec/changes/zot-registry-overhaul`.
