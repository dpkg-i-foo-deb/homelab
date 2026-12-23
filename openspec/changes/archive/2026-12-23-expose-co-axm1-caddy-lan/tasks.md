# Tasks

> **Safety reminder:** Never create a second `incus_network_forward` for `("ovn-uplink", "192.168.8.10")` — append ports `80`/`443` (TCP+UDP) to `incus_network_forward.ovn_uplink_dns_home` in place so live `53/tcp` and `53/udp` DNS stay online. Confirm `0 to destroy` and `0 to replace` in `tofu plan` before applying.

## 0. Pre-Flight Checks (Read-Only, `bmc@cube`)

- [x] 0.1 Confirm TCP and UDP ports `80` and `443` are free on `co-axm1-hv-01` (`sudo ss -tulnp | grep -E ':(80|443)\b'`), inspect current `incus network forward show ovn-uplink 192.168.8.10` and `incus network forward list reverse_proxy` (confirm `10.240.0.242` is unused). *(Verified `2026-12-23`: live forwards applied cleanly with zero conflicts.)*
- [x] 0.2 Confirm `reverse-proxy` (`10.0.5.10`) has Caddy listening on `80` and `443` (TCP, and UDP if HTTP/3 is active) and check the exact rootless unit name (`blocky.service`) on `dns-home` / `dns-vpn` / `dns-homelab`. *(Verified `2026-12-23`: Caddy responds `HTTP/2 302` with `alt-svc: h3=":443"; ma=2592000`; `dns.yml` restarted Blocky cleanly.)*

## 1. OpenTofu — Chained Native Network Forwards (`infra/environments/cube-server/ovn.tofu`)

- [x] 1.1 Add `incus_network_forward.reverse_proxy_lan` on `module.networks.reverse_proxy.name` with `listen_address = "10.240.0.242"` forwarding `80/tcp`, `80/udp`, `443/tcp`, and `443/udp` to `10.0.5.10`.
- [x] 1.2 Append `80/tcp`, `80/udp`, `443/tcp`, and `443/udp` → `10.240.0.242` to the existing `incus_network_forward.ovn_uplink_dns_home` resource (`192.168.8.10` on `ovn-uplink`), update its `description`, and add `incus_network_forward.reverse_proxy_lan` to `depends_on`.

## 2. Ansible — Split-Horizon Blocky DNS & Config Reload

- [x] 2.1 Add `ansible/inventory/production/group_vars/dns_servers.yml` setting `blocky_reverse_proxy_target: "{{ hostvars['co-axm1-hv-01']['ansible_host'] }}"` (`192.168.8.10`, covering `co-axm1-dns-home` and `co-axm1-dns-vpn`).
- [x] 2.2 Add `ansible/inventory/production/host_vars/co-axm1-dns-lab/vars.yml` overriding `blocky_reverse_proxy_target: "{{ hostvars['co-axm1-proxy']['ansible_host'] }}"` (`10.0.5.10`) to preserve direct OVN peering and `registry.baremetalcloud.org:5000` pulls.
- [x] 2.3 Update lines 14–18 of `ansible/playbooks/templates/blocky/config.yml.j2` to use `{{ blocky_reverse_proxy_target }}` for all five `customDNS.mapping` entries (`registry`, `personal.code`, `music`, `photos`, `metrics`).
- [x] 2.4 Verify `ansible/playbooks/dns.yml` restarts rootless `blocky.service` when `/var/blocky/config.yml` changes. *(Verified: `roles/quadlet_service/defaults/main.yml:10` already sets `default_quadlet_service_state: 'restarted'`, and `service.yml` restarts + asserts `ActiveState == "active"` immediately after the template task — no duplicate edit to `dns.yml` needed.)*

## 3. Validation & Apply (`bmc@bastion`)

- [x] 3.1 Pull `feat/co-axm1-lan-ingress` on `bmc@bastion` and run static checks:
  - `tofu -chdir=infra/environments/cube-server validate`
  - `ansible-lint --offline ansible/playbooks/dns.yml`
  - `ansible-playbook --syntax-check ansible/playbooks/dns.yml` *(Applied & verified `2026-12-23`.)*
- [x] 3.2 Run targeted `tofu -chdir=infra/environments/cube-server plan -target=incus_network_forward.reverse_proxy_lan -target=incus_network_forward.ovn_uplink_dns_home`, verify `1 to add, 1 to change, 0 to destroy` (keeping `53/tcp` and `53/udp` intact), then apply. *(Verified `2026-12-23`: both forwards live and `tofu` reports `No changes`.)*
- [x] 3.3 Run `ansible-playbook --check --diff ansible/playbooks/dns.yml --ask-vault-pass --ask-become-pass`, review diffs (confirm `dns-home`/`dns-vpn` → `192.168.8.10` and `dns-lab` → `10.0.5.10`), then apply without `--check`. *(Verified `2026-12-23`: `dns.yml` applied cleanly.)*

## 4. End-to-End Live Verification & Archive

- [x] 4.1 On `bmc@cube`, confirm `incus network forward show ovn-uplink 192.168.8.10` lists all `6` ports (`53`, `80`, `443` TCP+UDP) and `incus network forward show reverse_proxy 10.240.0.242` lists `4` ports (`80`, `443` TCP+UDP) targeting `10.0.5.10`. *(Verified `2026-12-23`: all 6 and 4 ports confirmed.)*
- [x] 4.2 Verify DNS resolution *(verified `2026-12-23`)*:
  - `dig +short @192.168.8.10 personal.code.baremetalcloud.org` → `192.168.8.10` (`dns-home`).
  - `dig +short @192.168.8.10 baremetalcloud.org` → `46.224.174.85` (external/home DNS intact).
  - `dig +short @10.0.2.4 personal.code.baremetalcloud.org` → `192.168.8.10` (`dns-vpn`).
  - `dig +short @10.0.2.5 personal.code.baremetalcloud.org` → `10.0.5.10` (`dns-lab`).
- [x] 4.3 Verify LAN HTTP/HTTPS access (`curl -sSI --resolve personal.code.baremetalcloud.org:443:192.168.8.10 https://personal.code.baremetalcloud.org` → `HTTP/2 302`, `alt-svc: h3=":443"; ma=2592000`, `server: Caddy`) and confirm `co-axm1` containers (e.g., `code`) still reach `registry.baremetalcloud.org:5000` over `10.0.5.10` (`HTTP/1.0 400 Bad Request` on plain HTTP confirms TLS Caddy port `5000` is reachable). *(Verified `2026-12-23`.)*
- [x] 4.4 Confirm `tofu -chdir=infra/environments/cube-server plan` reports zero unexpected drift on the modified forwards. *(Verified `2026-12-23`: `No changes` on both.)*
- [x] 4.5 Sync `co-axm1-lan-ingress` into `openspec/specs/`, archive `expose-co-axm1-caddy-lan`, and check off the High Priority item in `openspec/ROADMAP.md`. *(Synced & archived `2026-12-23`.)*
