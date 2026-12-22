# Tasks

## 1. Inventory and Group/Host Variable Migration

- [x] 1.1 Rewrite `ansible/inventory/production/hosts.yaml` with the new hostnames from `design.md` (preserving every `ansible_host` and `container_user`/`caddy_profile` value), replacing `cube_server`/`hetzner_vps` with `site_co_axm1`, `site_de_fsn1`, `onprem` (`children: site_co_axm1`), and `cloud` (`children: site_de_fsn1`); verify with `ansible-inventory --graph`.
- [x] 1.2 Move `ansible/playbooks/group_vars/cube_server.yml` to `ansible/inventory/production/group_vars/site_co_axm1.yml` and `ansible/playbooks/group_vars/hetzner_vps.yml` to `ansible/inventory/production/group_vars/site_de_fsn1.yml`, removing the old files; verify `registry_url` resolves correctly via `ansible-inventory --host co-axm1-code` (`:5000`) and `ansible-inventory --host de-fsn1-sec` (`:443`).
- [x] 1.3 Move `ansible/inventory/production/host_vars/hetzner-hypervisor/` to `ansible/inventory/production/host_vars/de-fsn1-hv-01/` and `ansible/inventory/production/host_vars/cube-hypervisor/` to `ansible/inventory/production/host_vars/co-axm1-hv-01/` (keeping `vault.yml` ciphertext untouched), and update `wg_hub_host` in `ansible/inventory/production/group_vars/wireguard_underlay.yml` to `de-fsn1-hv-01`; verify both hosts load all `wg_*` vars via `ansible-inventory --host` and confirm both `vault.yml` headers still start with `$ANSIBLE_VAULT;`.
- [x] 1.4 Update `wg_hub_host` in `ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/wireguard_underlay/defaults/main.yml` and the example hostnames in `ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/wireguard_underlay/README.md` to `de-fsn1-hv-01` and `co-axm1-hv-01`; verify with `ansible-lint` on the role.

## 2. Playbook and Template Reference Updates

- [x] 2.1 Update `hosts:` targets in `ansible/playbooks/monitoring.yml`, `ansible/playbooks/remote.yml`, `ansible/playbooks/reverse_proxy.yml`, `ansible/playbooks/security.yml`, and `ansible/playbooks/vpn.yml` to the new inventory hostnames; verify with `ansible-playbook --syntax-check` on each modified playbook and `ansible/playbooks/site.yml`.
- [x] 2.2 Update all `hostvars['...']` lookups in `ansible/playbooks/templates/blocky/config.yml.j2`, `ansible/playbooks/templates/caddy/sites/home-server/{code-server,grafana,immich,navidrome,woodpecker,zot}.caddy.j2`, and `ansible/playbooks/templates/caddy/sites/vps/{headscale,keycloak,termix,trilium,vaultwarden}.caddy.j2` to the new inventory hostnames; verify templates match the mapping table in `design.md`.

## 3. Repository-Wide Verification and Documentation

- [x] 3.1 Run a repo-wide grep across `ansible/` and `.woodpecker/` for all 20 legacy hostnames plus `cube_server` and `hetzner_vps` and confirm zero dangling references remain.
- [x] 3.2 Run `ansible-playbook --syntax-check ansible/playbooks/site.yml ansible/playbooks/wireguard_underlay.yml ansible/playbooks/monitoring.yml` and `ansible-lint ansible/playbooks/wireguard_underlay.yml ansible/ansible_collections/dpkg_i_foo_deb/homelab/roles/wireguard_underlay/` and confirm all checks pass.
- [x] 3.3 Update `AGENTS.md` overview section if needed to note the new site/AZ codes (`co-axm1`, `de-fsn1`) and hypervisor inventory names (`co-axm1-hv-01`, `de-fsn1-hv-01`) alongside the existing physical locations and IPs.

## 4. User Verification for Encrypted Vault Keys

- [ ] 4.1 User checks both encrypted `vault.yml` files (`co-axm1-hv-01` and `de-fsn1-hv-01`) for any `vault_wg_preshared_keys` entries keyed by `cube-hypervisor` or `hetzner-hypervisor` and renames them to `co-axm1-hv-01` / `de-fsn1-hv-01` if present; verify `ansible-playbook --check --diff ansible/playbooks/wireguard_underlay.yml --ask-vault-pass` shows only `# Peer:` / `# Hub:` comment changes (or no changes).

## Workflow follow-up

- Archive `ansible-inventory-migration` once verified so `openspec/specs/inventory-naming/spec.md` is created and `openspec/specs/wireguard-underlay/spec.md` reflects the new hostnames.
- Draft the next OpenSpec change (`deploy-ovn-ic`) using AZ names `co-axm1` and `de-fsn1` and hosts `co-axm1-hv-01` / `de-fsn1-hv-01`.
