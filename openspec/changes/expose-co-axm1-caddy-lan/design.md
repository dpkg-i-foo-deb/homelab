# Design

## Context

- `co-axm1`'s `ovn-uplink` (`10.240.0.1/24`, `ipv4.ovn.ranges = "10.240.0.10-10.240.0.250"`) intentionally isolates OVN container subnets (`scope link` routes) from the host LAN (`192.168.8.0/24`).
- `co-axm1` already uses a proven two-hop chained native `incus_network_forward` pattern for home DNS (matching `de-fsn1`'s public `46.224.174.85:80/443` pattern):
  - Outer hop: `incus_network_forward.ovn_uplink_dns_home` on `ovn-uplink`, `listen_address = "192.168.8.10"`, forwarding `53/tcp` and `53/udp` → `10.240.0.240:53`.
  - Inner hop: `incus_network_forward.dns_home` on `dns`, `listen_address = "10.240.0.240"`, forwarding `53/tcp` and `53/udp` → `10.0.2.2:53`.
- Full untruncated port search across `infra/` and `ansible/` confirmed zero existing bindings for TCP/UDP ports `80` or `443` on `co-axm1-hv-01` (`192.168.8.10`), with only port `53` forwarded and `8443` used by Incus API (`infra/environments/cube-server/providers.tofu:21`).
- `ansible/playbooks/templates/blocky/config.yml.j2` is shared by all three `dns_servers` (`co-axm1-dns-home` `10.0.2.2`, `co-axm1-dns-vpn` `10.0.2.4`, `co-axm1-dns-lab` `10.0.2.5`) and currently maps 5 hostnames (`registry`, `personal.code`, `music`, `photos`, `metrics`) to `{{ hostvars['co-axm1-proxy']['ansible_host'] }}` (`10.0.5.10`).
- Six `co-axm1` playbooks (`code.yml`, `streaming.yml`, `monitoring.yml`, `torrent.yml`, `automation.yml`, `reverse_proxy.yml`) pull images from `{{ registry_host }}.{{ internet_host }}:5000` (port `5000` is NOT forwarded on `192.168.8.10`).

## Goals / Non-Goals

- **Goals:**
  - Expose `co-axm1-proxy` (`10.0.5.10`) ports `80/tcp`, `80/udp`, `443/tcp`, `443/udp` on `192.168.8.10` using chained native `incus_network_forward` resources (zero custom `nftables`, zero `type = "proxy"`).
  - Resolve home LAN (`dns-home`) and VPN (`dns-vpn`) Blocky `customDNS.mapping` records to `192.168.8.10`.
  - Keep `dns-lab` (`10.0.2.5`) resolving those 5 records to `10.0.5.10` so internal OVN containers retain direct peering and `registry.baremetalcloud.org:5000` stays working.
  - Ensure `ansible/playbooks/dns.yml` restarts `blocky` when `/var/blocky/config.yml` changes.
- **Non-Goals:**
  - Exposing port `5000` on `192.168.8.10`, editing `de-fsn1-proxy`'s `/etc/hosts` (`private_reverse_proxy_host: '10.0.5.10'`), modifying `de-fsn1` forwards, or refactoring `dns.yml` into a role.

## Decisions

### Decision 1: Extend `ovn_uplink_dns_home` in place for `192.168.8.10`
- **Choice:** Keep resource name `incus_network_forward.ovn_uplink_dns_home` and append `80/tcp`, `80/udp`, `443/tcp`, and `443/udp` → `10.240.0.242` alongside existing `53/tcp` and `53/udp` → `10.240.0.240`, updating `description` to `"Host LAN forwards for DNS (10.240.0.240:53) and Caddy HTTP/HTTPS (10.240.0.242:80/443)"` and adding `incus_network_forward.reverse_proxy_lan` to `depends_on`.
- **Why:** Incus forbids creating a second `incus_network_forward` resource with the same `(network, listen_address)` pair (`("ovn-uplink", "192.168.8.10")`). Editing the existing resource updates the port list in place with zero DNS interruption and zero OpenTofu state moves.
- **Alternative rejected:** Renaming the resource to `ovn_uplink_lan` with a `moved` block — unnecessary churn for this change.

### Decision 2: Allocate `10.240.0.242` for `incus_network_forward.reverse_proxy_lan`
- **Choice:** Bind the inner forward on `module.networks.reverse_proxy.name` to `listen_address = "10.240.0.242"` (forwarding `80/tcp`, `80/udp`, `443/tcp`, `443/udp` → `10.0.5.10`).
- **Why:** `10.240.0.240` is actively used by `dns_home`, `10.240.0.241` was previously allocated to the retired `dns_homelab_legacy` forward, and `10.240.0.242` sits cleanly inside `10.240.0.10-10.240.0.250`. Mirrors `de-fsn1`'s `10.241.0.240` → `10.0.253.10` pattern exactly.
- **Alternative rejected:** `type = "proxy"` with `nat = true` — explicitly rejected by Incus on `nic_ovn` (verified during `linux-bridge-2-ovn`).

### Decision 3: Split-horizon Blocky DNS via `blocky_reverse_proxy_target`
- **Choice:**
  - Create `ansible/inventory/production/group_vars/dns_servers.yml`:
    ```yaml
    ---
    blocky_reverse_proxy_target: "{{ hostvars['co-axm1-hv-01']['ansible_host'] }}"
    ```
  - Create `ansible/inventory/production/host_vars/co-axm1-dns-lab/vars.yml`:
    ```yaml
    ---
    blocky_reverse_proxy_target: "{{ hostvars['co-axm1-proxy']['ansible_host'] }}"
    ```
  - Replace `{{ hostvars['co-axm1-proxy']['ansible_host'] }}` on lines 14–18 of `ansible/playbooks/templates/blocky/config.yml.j2` with `{{ blocky_reverse_proxy_target }}`.
- **Why:** Explicitly approved by the user after surfacing the `registry:5000` conflict. `co-axm1-dns-home` and `co-axm1-dns-vpn` return `192.168.8.10` (with `dns-vpn` to be revisited in the future HA ad-blocking VPN change), while `co-axm1-dns-lab` keeps `10.0.5.10` for direct local OVN peering and port `5000` pulls.
- **Caveat to check during apply:** Verify `ansible/playbooks/templates/caddy/sites/home-server/zot.caddy.j2` and Caddy's live config listen on `80`/`443` (and `443/udp` if HTTP/3 is active); no Caddy config change is needed because TLS terminates via DNS-01 (`letsencrypt_cloudflare_dns`) on the same domain names.

### Decision 4: Restart rootless `blocky.service` when config changes
- **Choice:** In `ansible/playbooks/dns.yml`, add a handler (or `register: blocky_config_result` + conditional restart) to restart rootless user systemd unit `blocky.service` (`become: true`, `become_user: "{{ container_user }}"`, `scope: user`, matching `quadlet_service`) whenever `/var/blocky/config.yml` changes.
- **Why:** Currently `dns.yml` only templates `/var/blocky/config.yml` and imports `quadlet_service`; without a restart, Blocky keeps serving the old in-memory `customDNS.mapping` until manually restarted.
- **Caveat to check during apply:** Confirm the exact systemd unit name (`blocky.service`) and `XDG_RUNTIME_DIR` environment handling in `roles/quadlet_service/` before finalizing the restart task.

## Risks & Mitigations

| Risk | Mitigation |
| --- | --- |
| Modifying `ovn_uplink_dns_home` briefly disrupts `192.168.8.10:53` | Verify `tofu plan` shows in-place update (`0 to destroy`, `0 to replace`), keeping `53/tcp` and `53/udp` intact. |
| Port `80` or `443` already bound on `co-axm1-hv-01` | Run `sudo ss -tulnp` pre-flight check on `bmc@cube` before `tofu apply`. |
| OVN container DNS hairpinning / broken `registry:5000` | Avoided completely by split-horizon `co-axm1-dns-lab` → `10.0.5.10`. |
| Stale Blocky answers after Ansible apply | Restart `blocky.service` on template change and verify live `dig` responses against `192.168.8.10`, `10.0.2.4`, and `10.0.2.5`. |
| Remote devbox lacks `tofu`, `ansible-*`, and SSH access | Validate syntax/lint/plan/apply on `bmc@bastion` and live checks on `bmc@cube` + LAN client. |
