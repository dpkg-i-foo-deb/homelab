# OVN-IC Fabric Role

Configures independent per-site OVS + OVN control planes (`co-axm1`, `de-fsn1`) interconnected via **OVN-IC** strictly over the encrypted `wg-ovn` WireGuard underlay (`10.250.0.0/24`).

## Design Highlights

- **Underlay-only exposure**: Local `NB`/`SB` databases remain on Unix sockets (`unix:/run/ovn/ovnnb_db.sock`, `unix:/run/ovn/ovnsb_db.sock`). Global `IC-NB` (`6645/tcp`) and `IC-SB` (`6646/tcp`) bind exclusively to `10.250.0.1` via `ptcp:<port>:10.250.0.1` (never `0.0.0.0` or the public IP).
- **Geneve over `wg-ovn`**: Configures `ovn-encap-type=geneve`, `ovn-encap-ip=<wg-ovn-ip>`, `ovn-encap-csum=true`, and `ovn-is-interconn=true` before starting `ovn-host`/`ovn-controller`, while preserving Debian's `/etc/openvswitch/system-id.conf` as the authoritative `system-id` (reconciling `external_ids:system-id` to match it so chassis/encap ownership never drifts).
- **Automatic route exchange**: Sets `NB_Global . name={{ ovn_az_name }}` with `options:ic-route-adv=true` and `options:ic-route-learn=true`.
- **Reboot-safe ordering**: Installs systemd drop-ins (`wait-wg-ovn.conf`) on `ovn-ic`, `ovn-controller`, and OVN-IC DB units so they wait for `wg-quick@wg-ovn.service` and restart automatically on failure.
- **Incus untouched**: Does not modify Incus settings, existing bridges, `vpn-gateway` (`51820–51823/udp`), or `wg-ovn` (`51830/udp`).

## Verification Commands (Run After Apply)

Read-only verification runs automatically after every apply (skipped in `--check` mode). To run only verification or skip it during maintenance:

```bash
# Run verification standalone
ansible-playbook ansible/playbooks/ovn_ic.yml --tags verify --ask-vault-pass

# Apply without running verification
ansible-playbook ansible/playbooks/ovn_ic.yml --skip-tags verify --ask-vault-pass
```

Manual checks on `de-fsn1-hv-01`:

```bash
# Confirm IC-NB/IC-SB listen ONLY on 10.250.0.1 (never 0.0.0.0 or 46.224.174.85)
sudo ss -tlnp | grep -E '664[1256]'

# Confirm both AZs and gateway chassis registered cleanly
sudo ovn-ic-sbctl --db=tcp:10.250.0.1:6646 show
```

On both `de-fsn1-hv-01` and `co-axm1-hv-01`:

```bash
sudo ovs-vsctl get Open_vSwitch . external_ids
sudo ovn-nbctl list NB_Global
```

## Rollback

```bash
sudo systemctl disable --now ovn-ic ovn-ic-db ovn-central ovn-host 2>/dev/null || true
sudo rm -f /etc/default/ovn-ic /etc/systemd/system/ovn-ic*.service.d/wait-wg-ovn.conf /etc/systemd/system/ovn-ovsdb-server-ic-*.service.d/wait-wg-ovn.conf
sudo systemctl daemon-reload
```
