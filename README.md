# Homelab

Hybrid Infrastructure-as-Code homelab split across two independent **Incus** sites interconnected over a **WireGuard + OVN-IC** overlay fabric:

- **`co-axm1`** (`cube-server`, Armenia/Quindío, Colombia — on-prem) — local workloads, home LAN DNS & reverse proxy, Zot registry, Woodpecker CI, media, and observability.
- **`de-fsn1`** (`vps-hetzner`, Falkenstein, Germany — cloud) — public-facing ingress, identity/secrets, remote access, VPN control plane, and knowledge management.

> **Navigation:** [AGENTS.md](AGENTS.md) · [Roadmap](openspec/ROADMAP.md) · [Living Specs](openspec/specs/) · [OpenSpec Archive](openspec/changes/archive/) · [License](LICENSE)
>
> **Zero-drift IaC:** This repository is the single source of truth for all infrastructure, service, and cluster configuration (OpenTofu + Ansible); manual commands are reserved strictly for running playbooks, applying OpenTofu, and troubleshooting.

---

## Architecture at a Glance

| Property | `co-axm1` (`cube-server`) | `de-fsn1` (`vps-hetzner`) |
| --- | --- | --- |
| **Hypervisor** | `co-axm1-hv-01` (`192.168.8.10`) | `de-fsn1-hv-01` (`46.224.174.85`) |
| **Incus Remote / Role** | `cube` · bare metal (NetworkManager) | `hetzner-vps` · cloud VPS (`ifupdown`) |
| **Overlay Underlay (`wg-ovn`)** | `10.250.0.2/24` (spoke, MTU `1420`) | `10.250.0.1/24` (hub + OVN-IC DBs, UDP `51830`) |
| **Rescue VPN (`wg-rescue`)** | `10.255.0.2/24` (spoke, MTU `1420`) | `10.255.0.1/24` (hub, UDP `51820`; admin clients `.100+`) |
| **OVN Uplink Bridge** | `ovn-uplink` (`10.240.0.1/24`, range `.10–.250`) | `ovn-uplink` (`10.241.0.1/24`, range `.10–.250`) |
| **Workload Subnets (MTU `1360`)** | `10.0.0.0/24`–`10.0.8.0/24` | `10.0.250.0/24`, `10.0.251.0/24`, `10.0.253.0/24`, `10.0.254.0/24`, `10.0.255.0/24` |
| **Ingress Entry** | `192.168.8.10` (`53`, `80`, `443` TCP+UDP) | `46.224.174.85` (`80`, `443` TCP+UDP) |
| **Hypervisor OOB Hardening** | `powertop` disabled, bare-metal PM lock, `enp4s0` metric `100` / USB rescue `600` | `powertop` disabled, `50-cloud-init` untouched |

---

## 1. Multi-Site Network & OVN-IC Fabric

All workload networks are native Incus OVN networks (`bridge.mtu = 1360`, `ipv4.nat = true`, `ipv6.address = "none"`) riding Geneve encapsulation over `wg-ovn` (`10.250.0.0/24`, MTU `1420`). Same-name networks peer via `ovn-ic`, while cross-name networks peer via point-to-point `ovn-ic-peer` transit switches.

A separate, OVN-independent rescue WireGuard mesh (`wg-rescue`, `10.255.0.0/24`, UDP `51820`) connects both hypervisors and roaming operator clients (`.100+`, e.g., `tab-admin-01` at `10.255.0.100`) for direct SSH independent of reverse proxies or OVN.

```mermaid
flowchart LR
  subgraph CO["co-axm1 (cube-server · 192.168.8.10)"]
    co_up["ovn-uplink (10.240.0.1/24)"]
    co_wg["wg-ovn (10.250.0.2/24 · spoke)"]
    co_rescue["wg-rescue (10.255.0.2/24 · spoke)"]
    co_trusted["trusted (10.0.0.0/24)"]
    co_mgmt["management (10.0.1.0/24)"]
    co_dns["dns (10.0.2.0/24)"]
    co_data["data (10.0.3.0/24)"]
    co_torrent["torrent (10.0.4.0/24)"]
    co_rp["dmz (10.0.5.0/24)"]
    co_mon["monitoring (10.0.7.0/24)"]
    co_untrusted["untrusted (10.0.8.0/24)"]
    co_smoke["ovn-smoke (10.242.1.0/24 · test)"]
  end

  subgraph DE["de-fsn1 (vps-hetzner · 46.224.174.85)"]
    de_up["ovn-uplink (10.241.0.1/24)"]
    de_wg["wg-ovn (10.250.0.1/24 · hub + IC DBs)"]
    de_rescue["wg-rescue (10.255.0.1/24 · hub)"]
    de_data["data (10.0.250.0/24)"]
    de_mgmt["management (10.0.251.0/24)"]
    de_dmz["dmz (10.0.253.0/24)"]
    de_trusted["trusted (10.0.254.0/24)"]
    de_mon["monitoring (10.0.255.0/24)"]
    de_smoke["ovn-smoke (10.242.2.0/24 · test)"]
  end

  tab["tab-admin-01 (10.255.0.100/24 · Android)"]

  co_wg <-->|"WireGuard UDP 51830 (Geneve MTU 1360)"| de_wg
  co_rescue <-->|"WireGuard UDP 51820 (rescue SSH)"| de_rescue
  tab <-->|"WireGuard UDP 51820"| de_rescue

  co_trusted <-->|"ovn-ic: trusted"| de_trusted
  co_mgmt <-->|"ovn-ic: management"| de_mgmt
  co_data <-->|"ovn-ic: data"| de_data
  co_rp <-->|"ovn-ic: dmz"| de_dmz
  co_mon <-->|"ovn-ic: monitoring"| de_mon
  co_smoke <-->|"ovn-ic: ovn-smoke"| de_smoke

  co_dns <-->|"ovn-ic-peer: dns-mgmt"| de_mgmt
  co_mon <-->|"ovn-ic-peer: monitoring-mgmt"| de_mgmt
  co_torrent <-->|"ovn-ic-peer: torrent-mgmt"| de_mgmt
  co_untrusted <-->|"ovn-ic-peer: untrusted-mgmt"| de_mgmt

  co_up --- co_rp
  co_up --- co_dns
  de_up --- de_dmz

  co_mgmt <--> co_trusted
  co_mgmt <--> co_rp
  co_mgmt <--> co_dns
  co_mgmt <--> co_mon
  co_mgmt <--> co_torrent
  co_mgmt <--> co_untrusted
  co_rp <--> co_trusted
  co_rp <--> co_dns
  co_rp <--> co_mon
  co_dns <--> co_trusted
  co_dns <--> co_torrent
  co_dns <--> co_mon
  co_dns <--> co_untrusted
  co_trusted <--> co_mon
  co_data <--> co_trusted
  co_data <--> co_mgmt
  co_data <--> co_mon
  co_data <--> co_dns
  co_data <--> co_rp

  de_mgmt <--> de_dmz
  de_mgmt <--> de_trusted
  de_dmz <--> de_trusted
  de_dmz <--> de_mon
  de_mgmt <--> de_mon
  de_mon <--> de_trusted
  de_data <--> de_trusted
  de_data <--> de_mgmt
  de_data <--> de_mon
  de_data <--> de_dmz
```

> **Note:** `ovn-smoke` is a temporary smoke-test network slated for cleanup (see [ROADMAP.md](openspec/ROADMAP.md)). Legacy Linux bridges, both `transit` networks, and both `vpn-gateway` containers have been retired.

---

## 2. Ingress & Split-Horizon DNS Flow

External and home LAN traffic enters exclusively through chained native `incus_network_forward` resources (zero custom `nftables` rules). All public Cloudflare DNS records are strictly **DNS-only** (grey cloud; Caddy with OWASP Coraza WAF is the sole reverse proxy). Blocky DNS uses literal-IP DoH upstreams and serves split-horizon answers for `co-axm1` services so LAN/VPN clients hit Caddy via `192.168.8.10` while internal OVN containers reach `10.0.5.10` directly (serving `registry.baremetalcloud.org`, `s3.baremetalcloud.org`, `metrics.baremetalcloud.org` [Perses + native Keycloak OIDC], and `status.baremetalcloud.org` [Gatus] over canonical HTTPS `:443` with local-first failover).

```mermaid
flowchart LR
  lan["Home LAN (192.168.8.0/24)"]
  router["GL-MT6000 Router (192.168.8.1)"]
  inet["Public Internet"]
  cf["Cloudflare DNS (DNS-only · no proxy)"]
  doh["DoH Upstreams (1.1.1.1 · 8.8.8.8)"]

  subgraph CO_ING["co-axm1 Ingress & DNS"]
    co_fwd["ovn-uplink forward (192.168.8.10)"]
    co_dns_fwd["dns forward (10.240.0.240:53)"]
    co_rp_fwd["dmz forward (10.240.0.242:80/443)"]
    dns_home["dns-home (10.0.2.2 · Blocky)"]
    dns_vpn["dns-vpn (10.0.2.4 · Blocky)"]
    dns_lab["dns-lab (10.0.2.5 · Blocky)"]
    co_caddy["co-axm1-proxy (10.0.5.10 · Caddy + Coraza)"]
    co_wkld["co-axm1 OVN Containers"]
    co_s3["co-axm1-db-01 (10.0.3.10:3900 · Garage S3)"]
  end

  subgraph DE_ING["de-fsn1 Public Ingress & DNS"]
    de_fwd["ovn-uplink forward (46.224.174.85:80/443)"]
    de_dmz_fwd["dmz forward (10.241.0.240:80/443)"]
    de_caddy["de-fsn1-proxy (10.0.253.10 · Caddy + Coraza)"]
    de_dns_lab["de-fsn1-dns-lab (10.0.254.5 · Blocky)"]
    de_s3["de-fsn1-db-01 (10.0.250.10:3900 · Garage S3)"]
  end

  lan --> router
  router -->|"TCP/UDP 53"| co_fwd
  lan -->|"TCP/UDP 80 & 443"| co_fwd
  co_fwd -->|"53"| co_dns_fwd --> dns_home
  co_fwd -->|"80/443"| co_rp_fwd --> co_caddy

  co_wkld -->|"DNS 53"| dns_lab
  dns_home -->|"DoH 443"| doh
  dns_vpn -->|"DoH 443"| doh
  dns_lab -->|"DoH 443"| doh
  de_dns_lab -->|"DoH 443"| doh

  dns_home -.->|"local hosts -> 192.168.8.10"| co_fwd
  dns_vpn -.->|"local hosts -> 192.168.8.10"| co_fwd
  dns_lab -.->|"registry.baremetalcloud.org & s3.baremetalcloud.org -> 10.0.5.10"| co_caddy
  de_dns_lab -.->|"registry.baremetalcloud.org & s3.baremetalcloud.org -> 10.0.253.10"| de_caddy

  inet -->|"public_dns.yml A records"| cf -.->|"46.224.174.85"| de_fwd
  inet -->|"TCP/UDP 80 & 443"| de_fwd --> de_dmz_fwd --> de_caddy
  de_caddy -.->|"cross-site ovn-ic: dmz"| co_caddy
  co_caddy -->|"s3.baremetalcloud.org (local-first)"| co_s3
  de_caddy -->|"s3.baremetalcloud.org (local-first)"| de_s3
```

---

## 3. Workloads & Services Topology

All application workloads run as rootless/Quadlet Podman containers inside Incus system containers across both sites.

```mermaid
flowchart TB
  subgraph CO_W["co-axm1 (cube-server)"]
    direction LR
    subgraph CO_T["trusted (10.0.0.0/24)"]
      media["co-axm1-media (10.0.0.13) · Navidrome · Immich"]
      reg["co-axm1-reg (10.0.0.14) · Zot Registry"]
      code["co-axm1-code (10.0.0.15) · code-server · oauth2-proxy"]
    end
    subgraph CO_M["management (10.0.1.0/24)"]
      bastion["co-axm1-bastion (10.0.1.10) · Ansible · OpenTofu state"]
      ci["co-axm1-ci (10.0.1.11) · Woodpecker Server + Agent"]
    end
    subgraph CO_D["dns (10.0.2.0/24)"]
      dh["co-axm1-dns-home (10.0.2.2) · Blocky"]
      dv["co-axm1-dns-vpn (10.0.2.4) · Blocky"]
      dl["co-axm1-dns-lab (10.0.2.5) · Blocky"]
    end
    subgraph CO_DATA["data (10.0.3.0/24)"]
      cdb["co-axm1-db-01 (10.0.3.10) · Garage S3 · PostgreSQL 19 (replica)"]
    end
    subgraph CO_OTHER["dmz · monitoring · torrent"]
      cp["co-axm1-proxy (10.0.5.10) · Caddy (:9180/metrics)"]
      cm["co-axm1-mon (10.0.7.10) · Perses · Gatus · Prometheus · Thanos · VictoriaLogs · OTel · Alertmanager"]
      ct["torrent (10.0.4.10) · qBittorrent (playbook-only)"]
    end
  end

  subgraph DE_W["de-fsn1 (vps-hetzner)"]
    direction LR
    subgraph DE_DATA["data (10.0.250.0/24)"]
      ddb["de-fsn1-db-01 (10.0.250.10) · Garage S3 · PostgreSQL 19 (primary) · pgBackRest"]
    end
    subgraph DE_M["management (10.0.251.0/24)"]
      rem["de-fsn1-remote (10.0.251.10) · Termix"]
    end
    subgraph DE_MON["monitoring (10.0.255.0/24)"]
      dm["de-fsn1-mon (10.0.255.10) · Perses · Gatus · Prometheus · Thanos Sidecar · OTel"]
    end
    subgraph DE_P["dmz (10.0.253.0/24)"]
      dp["de-fsn1-proxy (10.0.253.10) · Caddy (:9180/metrics)"]
    end
    subgraph DE_T["trusted (10.0.254.0/24)"]
      sec["de-fsn1-sec (10.0.254.10) · Vaultwarden · Keycloak · Postgres"]
      km["de-fsn1-km (10.0.254.11) · TriliumNext · oauth2-proxy"]
      vpn["de-fsn1-vpn (10.0.254.12) · Headscale"]
      dreg["de-fsn1-reg (10.0.254.13) · Zot Registry (HA Sync)"]
      ddns["de-fsn1-dns-lab (10.0.254.5) · Blocky DNS (OVN → 10.0.253.10)"]
    end
  end
```

---

## 4. IaC & CI/CD Delivery Workflow

Infrastructure provisioning (OpenTofu) runs from `co-axm1-bastion`, while configuration management (Ansible) runs both manually from `bastion` and automatically via Woodpecker CI on merges to `main` (plus a daily `03:00` scheduled `site.yml` run).

```mermaid
flowchart LR
  dev["Feature Branch (local / agent)"]
  pr["Pull Request (review + checks)"]
  main["main branch"]
  wp["Woodpecker CI (co-axm1-ci · .woodpecker/)"]
  cron["Daily Cron (03:00 · site.yml)"]
  bastion["co-axm1-bastion (OpenTofu state + Ansible)"]
  incus["Incus APIs (cube · hetzner-vps)"]
  hosts["22 Managed Hosts (co-axm1 + de-fsn1)"]

  dev --> pr --> main
  main -->|"push path filters"| wp
  cron --> wp
  wp -->|"ansible-playbook (vault + SSH secrets)"| hosts
  bastion -->|"tofu plan / apply (lxc/incus 1.2.1)"| incus
  bastion -->|"manual validate / check / apply"| hosts
```

---

## Reference Tables

### Networks & Subnets

| Site | Network | Type | CIDR | MTU | Notes |
| --- | --- | --- | --- | --- | --- |
| Both | `wg-ovn` | WireGuard | `10.250.0.0/24` | `1420` | Underlay (`de-fsn1` `.1` hub, `co-axm1` `.2` spoke, UDP `51830`) |
| Both | `wg-rescue` | WireGuard | `10.255.0.0/24` | `1420` | Rescue SSH (`de-fsn1` `.1` hub, `co-axm1` `.2` spoke, admin clients `.100+`, UDP `51820`) |
| `co-axm1` | `ovn-uplink` | Bridge | `10.240.0.1/24` | `1500` | OVN external range `10.240.0.10-10.240.0.250` |
| `co-axm1` | `trusted` | OVN | `10.0.0.1/24` | `1360` | Peered with `de-fsn1` `trusted` via `ovn-ic` |
| `co-axm1` | `management` | OVN | `10.0.1.1/24` | `1360` | Peered with `de-fsn1` `management` via `ovn-ic` |
| `co-axm1` | `dns` | OVN | `10.0.2.1/24` | `1360` | Peered with `de-fsn1` `management` via `dns-mgmt` |
| `co-axm1` | `data` | OVN | `10.0.3.1/24` | `1360` | Restricted datastore tier; peered with `de-fsn1` `data` via `ovn-ic` |
| `co-axm1` | `torrent` | OVN | `10.0.4.1/24` | `1360` | Peered with `de-fsn1` `management` via `torrent-mgmt` |
| `co-axm1` | `dmz` | OVN | `10.0.5.1/24` | `1360` | Peered with `de-fsn1` `dmz` via `ovn-ic` |
| `co-axm1` | `monitoring` | OVN | `10.0.7.1/24` | `1360` | Peered with `de-fsn1` `management` via `monitoring-mgmt` |
| `co-axm1` | `untrusted` | OVN | `10.0.8.1/24` | `1360` | Peered with `de-fsn1` `management` via `untrusted-mgmt` |
| `co-axm1` | `ovn-smoke` | OVN | `10.242.1.1/24` | `1360` | Temporary cross-site smoke test network |
| `de-fsn1` | `ovn-uplink` | Bridge | `10.241.0.1/24` | `1500` | OVN external range `10.241.0.10-10.241.0.250` |
| `de-fsn1` | `data` | OVN | `10.0.250.1/24` | `1360` | Restricted datastore tier; peered with `co-axm1` `data` via `ovn-ic` |
| `de-fsn1` | `management` | OVN | `10.0.251.1/24` | `1360` | Peered with `co-axm1` `management` + remote `*-mgmt` |
| `de-fsn1` | `dmz` | OVN | `10.0.253.1/24` | `1360` | Peered with `co-axm1` `dmz` via `ovn-ic` |
| `de-fsn1` | `trusted` | OVN | `10.0.254.1/24` | `1360` | Peered with `co-axm1` `trusted` via `ovn-ic` |
| `de-fsn1` | `monitoring` | OVN | `10.0.255.1/24` | `1360` | Peered with `co-axm1` `monitoring` via `ovn-ic` |
| `de-fsn1` | `ovn-smoke` | OVN | `10.242.2.1/24` | `1360` | Temporary cross-site smoke test network |

### Active Containers & Services

| Site | Inventory Hostname | Network | IP | Services |
| --- | --- | --- | --- | --- |
| `co-axm1` | `co-axm1-media` | `trusted` | `10.0.0.13` | Navidrome, Immich (server + ML + DB/cache) |
| `co-axm1` | `co-axm1-reg` | `trusted` | `10.0.0.14` | Zot container registry (active-active sync w/ `de-fsn1-reg`) |
| `co-axm1` | `co-axm1-code` | `trusted` | `10.0.0.15` | `code-server`, `oauth2-proxy` |
| `co-axm1` | `co-axm1-bastion` | `management` | `10.0.1.10` | Ansible control workspace, OpenTofu state |
| `co-axm1` | `co-axm1-ci` | `management` | `10.0.1.11` | Woodpecker CI server + agent |
| `co-axm1` | `co-axm1-dns-home` | `dns` | `10.0.2.2` | Blocky DNS (LAN → `192.168.8.10`) |
| `co-axm1` | `co-axm1-dns-vpn` | `dns` | `10.0.2.4` | Blocky DNS (VPN → `192.168.8.10`) |
| `co-axm1` | `co-axm1-dns-lab` | `dns` | `10.0.2.5` | Blocky DNS (OVN → `10.0.5.10`) |
| `co-axm1` | `co-axm1-db-01` | `data` | `10.0.3.10` | Garage S3 (`rf=2`), PostgreSQL 19 async replica |
| `co-axm1` | `torrent` *(not in `hosts.yaml`)* | `torrent` | `10.0.4.10` | qBittorrent (`ansible/playbooks/torrent.yml`) |
| `co-axm1` | `co-axm1-proxy` | `dmz` | `10.0.5.10` | Caddy (`home-server`, `:9180/metrics`) |
| `co-axm1` | `co-axm1-mon` | `monitoring` | `10.0.7.10` | Perses (`:3000`, Keycloak OIDC), Gatus (`:8080`), Prometheus (`:9090`), Thanos (`sidecar`/`query`/`store`/`compact`), VictoriaLogs (`:9428`), OTel Collector, Alertmanager |
| `de-fsn1` | `de-fsn1-db-01` | `data` | `10.0.250.10` | Garage S3 (`rf=2`), PostgreSQL 19 primary, `pgBackRest` (`s3.baremetalcloud.org`, Sun full / Mon–Sat diff) |
| `de-fsn1` | `de-fsn1-remote` | `management` | `10.0.251.10` | Termix |
| `de-fsn1` | `de-fsn1-mon` | `monitoring` | `10.0.255.10` | Perses (`:3000`, Keycloak OIDC), Gatus (`:8080`), Prometheus (`:9090`), Thanos Sidecar, OTel Collector (forwarder) |
| `de-fsn1` | `de-fsn1-proxy` | `dmz` | `10.0.253.10` | Caddy (`vps`, `:9180/metrics`) |
| `de-fsn1` | `de-fsn1-dns-lab` *(Incus: `dns-hetzner`)* | `trusted` | `10.0.254.5` | Blocky DNS (OVN → `10.0.253.10`, enforced on `dmz`/`management`/`trusted`) |
| `de-fsn1` | `de-fsn1-sec` | `trusted` | `10.0.254.10` | Vaultwarden, Keycloak, PostgreSQL |
| `de-fsn1` | `de-fsn1-km` | `trusted` | `10.0.254.11` | TriliumNext, `oauth2-proxy` |
| `de-fsn1` | `de-fsn1-vpn` | `trusted` | `10.0.254.12` | Headscale |
| `de-fsn1` | `de-fsn1-reg` | `trusted` | `10.0.254.13` | Zot container registry (active-active sync w/ `co-axm1-reg`) |

### Active `incus_network_forward` Rules

| Site | Outer Forward (`ovn-uplink`) | Ports (TCP + UDP) | Inner OVN Forward | Target Container |
| --- | --- | --- | --- | --- |
| `co-axm1` | `192.168.8.10` | `53` | `10.240.0.240` (`dns`) | `10.0.2.2:53` (`dns-home`) |
| `co-axm1` | `192.168.8.10` | `80`, `443` | `10.240.0.242` (`dmz`) | `10.0.5.10:80/443` (`co-axm1-proxy`) |
| `de-fsn1` | `46.224.174.85` | `80`, `443` | `10.241.0.240` (`dmz`) | `10.0.253.10:80/443` (`de-fsn1-proxy`) |

---

## Repository Layout

```text
.
├── infra/environments/
│   ├── cube-server/       # OpenTofu (.tofu) for co-axm1 Incus networks, storage, instances, forwards
│   └── vps-hetzner/       # OpenTofu (.tofu) for de-fsn1 Incus networks, storage, instances, forwards
├── ansible/
│   ├── ansible_collections/dpkg_i_foo_deb/homelab/roles/  # Role-owned tasks, templates, verify.yml
│   ├── inventory/production/                              # hosts.yaml, group_vars/, host_vars/
│   └── playbooks/                                         # site.yml + per-stack playbooks
├── .woodpecker/           # Woodpecker CI/CD pipelines (auto-deploy on main + daily 03:00 cron)
├── openspec/              # ROADMAP.md, living specs/, active & archived changes/
├── scripts/               # Standalone helper scripts
└── AGENTS.md              # Architecture conventions, safety rules, and agent guidance
```

---

## Validation Commands

Never push unverified changes to `main` (Woodpecker auto-deploys from `main`). Run checks relevant to what changed from `co-axm1-bastion`:

```bash
# Ansible
ansible-lint ansible/playbooks/
ansible-playbook --syntax-check ansible/playbooks/site.yml
ansible-playbook --check --diff ansible/playbooks/<playbook>.yml

# OpenTofu (state lives on bastion — validate syntax/schema only elsewhere)
tofu -chdir=infra/environments/cube-server validate
tofu -chdir=infra/environments/vps-hetzner validate
```

---

## Documentation & Safety Conventions

- **Keep diagrams in sync:** Any commit or PR that modifies networks, subnets, OVN peerings, `incus_network_forward` rules, hypervisors, containers, services, DNS routing, or CI/CD flows MUST update the affected Mermaid diagram(s) and tables in this README in the same change.
- **Secrets stay encrypted:** Never commit plaintext secrets or decrypted Ansible Vault values.
- **License:** [GNU General Public License v3.0](LICENSE)
