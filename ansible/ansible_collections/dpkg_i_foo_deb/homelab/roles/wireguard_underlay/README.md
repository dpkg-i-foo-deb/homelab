# WireGuard Underlay Role

Manages a single encrypted host-level WireGuard hub-and-spoke underlay (`wg-ovn` in production; role default `wg0`, `10.250.0.0/24`, UDP `51830`) designed to carry OVS/OVN Geneve tunnels without interfering with legacy `vpn-gateway` (`51820-51823/udp`), existing Incus bridges, or out-of-band hypervisor access.

## Key Tuning & Safety Defaults

- **Port `51830/udp`**: Avoids colliding with the existing `vpn-gateway` proxy devices on `0.0.0.0:51820-51823`.
- **MTU `1420`**: Safe for IPv4/IPv6 over standard `1500` Ethernet paths, leaving headroom for downstream OVN Geneve overhead (`~58` bytes → target OVN logical MTU `1360`).
- **Keepalive `25`**: Set on spoke peers targeting the hub so NAT mappings stay open.
- **Routing**: `AllowedIPs` is strictly scoped to `10.250.0.0/24` (on spokes) and `<spoke_ip>/32` (on the hub); `0.0.0.0/0` is rejected by pre-flight assertions.
- **Sysctl**: Writes `/etc/sysctl.d/90-wireguard-underlay.conf` with `net.ipv4.ip_forward = 1` (hub only) and loose `rp_filter = 2` (all nodes). Does not duplicate `99-network-tuning.conf`.
- **Live reloads**: Changes to `/etc/wireguard/wg-ovn.conf` trigger `wg syncconf` via handler so adding a new spoke does not drop active tunnels.

## Secret Schema (`host_vars/<host>/vault.yml`)

Each host in `wireguard_underlay` splits its variables under `ansible/inventory/production/host_vars/<host>/`:

- `vars.yml` (plaintext, readable in git diffs): `wg_role`, `wg_address`, `wg_public_key`, and (for the hub) `wg_endpoint`.
- `vault.yml` (encrypted with `ansible-vault`):

```yaml
---
vault_wg_private_key: "<base64-private-key>"

# Optional post-quantum preshared keys, keyed by peer inventory hostname:
# On a spoke, key by the hub hostname:
# vault_wg_preshared_keys:
#   de-fsn1-hv-01: "<base64-psk>"
#
# On the hub, key by each spoke hostname:
# vault_wg_preshared_keys:
#   co-axm1-hv-01: "<base64-psk>"
```

### Generate Keys and Create Encrypted Vault Files

Generate each host's keypair (run on a trusted machine or directly on each host):

```bash
umask 077
wg genkey | tee privatekey | wg pubkey > publickey
# Optional PSK per spoke-hub pair:
wg genpsk > psk
```

Create the encrypted vault file for each host:

```bash
ansible-vault create ansible/inventory/production/host_vars/de-fsn1-hv-01/vault.yml
ansible-vault create ansible/inventory/production/host_vars/co-axm1-hv-01/vault.yml
```

Copy each host's `publickey` into its `vars.yml` as `wg_public_key: "..."`, then securely delete any temporary plaintext key files.

## Onboarding a New Spoke

1. Add the host to `wireguard_underlay` in `ansible/inventory/production/hosts.yaml`.
2. Create `ansible/inventory/production/host_vars/<new-host>/vars.yml` with `wg_role: spoke`, the next free IP in `10.250.0.0/24` (e.g., `10.250.0.3/24`), and its `wg_public_key`.
3. Create encrypted `ansible/inventory/production/host_vars/<new-host>/vault.yml` with `vault_wg_private_key` (and optional `vault_wg_preshared_keys` on both the new spoke and the hub).
4. Run:

```bash
ansible-playbook --check --diff ansible/playbooks/wireguard_underlay.yml --ask-vault-pass
ansible-playbook ansible/playbooks/wireguard_underlay.yml --ask-vault-pass
```

## Verification

Read-only verification runs automatically after every apply (skipped in `--check` mode). To run only verification or skip it during maintenance:

```bash
# Run verification standalone
ansible-playbook ansible/playbooks/wireguard_underlay.yml --tags verify --ask-vault-pass

# Apply without running verification
ansible-playbook ansible/playbooks/wireguard_underlay.yml --skip-tags verify --ask-vault-pass
```

## Troubleshooting Nested Tunnels

If packet truncation or drops appear under heavy load once OVN Geneve is stacked on top of `wg-ovn`, test disabling GRO on `wg-ovn`:

```bash
sudo ethtool -K wg-ovn gro off
```
