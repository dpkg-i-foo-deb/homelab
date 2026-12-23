# Proposal: Deploy Blocky DNS on `de-fsn1` & Enforce DNS Across Hetzner Networks

## Why

Termix (`https://termix.baremetalcloud.org`, `de-fsn1-remote` at `10.0.251.10`) fails Keycloak OIDC login with:

> `External sign-in failed: OIDC authentication failed`

Live investigation (`0.1`–`0.4`) proved the root cause (**H1**):
- `de-fsn1-remote` resolves `auth.baremetalcloud.org` to `46.224.174.85` (Hetzner public IP).
- Connections from inside `de-fsn1` OVN networks to `46.224.174.85:443` **time out** (no hairpin NAT on `ovn-uplink`).
- Connecting directly to `de-fsn1-proxy` (`10.0.253.10:443`) with `--resolve` returns **`HTTP 200`** with valid Let's Encrypt TLS.
- The earlier `/etc/hosts` + Quadlet `hosts:` workaround in `remote.yml` was **rejected and reverted** as flimsy.

The proper, permanent fix matching `co-axm1` (`cube-server`) is to deploy **Blocky DNS** on `de-fsn1` (`de-fsn1-dns-lab`, existing Incus container `dns-hetzner` at `10.0.254.5`) and enforce `"dns.nameservers" = "10.0.254.5"` on all `vps-hetzner` OVN networks.

## What Changes

1. **Revert workaround:** Remove the rejected `/etc/hosts` + Quadlet `hosts:` override from `ansible/playbooks/remote.yml` (keeping only the read-only `tags: [verify]` checks).
2. **Enroll `de-fsn1-dns-lab` in Ansible** (zero reinstall — uses the existing OpenTofu `dns-hetzner` container at `10.0.254.5` on `trusted`):
   - Add `de-fsn1-dns-lab` to `dns_servers` and `site_de_fsn1` in `ansible/inventory/production/hosts.yaml`.
   - Add `ansible/inventory/production/host_vars/de-fsn1-dns-lab/vars.yml` pointing `blocky_reverse_proxy_target` to `de-fsn1-proxy` (`10.0.253.10`).
3. **Extend Blocky split-horizon mappings** in `ansible/playbooks/templates/blocky/config.yml.j2`:
   - Map `de-fsn1` public services (`auth`, `termix`, `vaultwarden`, `trilium`, `vpn`, `registry`) to `10.0.253.10` (`de-fsn1-proxy`) on `de-fsn1-dns-lab` (and keep `co-axm1` mappings intact).
4. **Enforce Blocky DNS on all `de-fsn1` OVN networks** (mirroring `cube-server`):
   - Set `"dns.nameservers" = "10.0.254.5"` in `infra/environments/vps-hetzner/networks/{dmz,management,trusted}.tofu`.
   - `dns-hetzner` itself uses static `/etc/resolv.conf` (managed by `dns.yml`, `systemd-resolved` stopped) so there is zero DNS bootstrap loop even while living on `trusted`.
5. **Verify end-to-end:** Run `base.yml` + `dns.yml` on `de-fsn1-dns-lab`, renew DHCP leases on `de-fsn1` containers, verify `remote.yml --tags verify` passes without any `/etc/hosts` hack, and verify interactive Termix OIDC login works.
6. **Update living docs:** Update `README.md` Mermaid diagrams and tables (`de-fsn1-dns-lab`, `dns.nameservers = 10.0.254.5`), and check off the matching `ROADMAP.md` item (*Enforce Blocky DNS usage on `de-fsn1` instances*).

## Impact

- **Affected hosts/files:** `dns-hetzner` / `de-fsn1-dns-lab` (`10.0.254.5`), `infra/environments/vps-hetzner/networks/{dmz,management,trusted}.tofu`, `ansible/inventory/production/hosts.yaml`, `ansible/inventory/production/host_vars/de-fsn1-dns-lab/vars.yml`, `ansible/playbooks/templates/blocky/config.yml.j2`, `ansible/playbooks/remote.yml`, `README.md`, `openspec/ROADMAP.md`.
- **Paused change:** `openspec/changes/zot-registry-overhaul` remains paused until Termix OIDC is verified healthy.
- **Non-goals:** Do not add `/etc/hosts` overrides, do not disable TLS verification, and do not break out-of-band hypervisor access (`46.224.174.85`).
