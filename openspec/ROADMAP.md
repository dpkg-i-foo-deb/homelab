# Homelab OpenSpec Roadmap

Central, vendor-neutral backlog of future OpenSpec proposals and maintenance tasks for this repository.

> **How to use this file:**
> - Historical completed work lives in `openspec/changes/archive/`; living requirements live in `openspec/specs/`.
> - When starting a task below, create a feature branch, run `/openspec-propose` to write its planning artifacts, and update its status here when archived.
> - Do not duplicate completed tasks — e.g., legacy bridge/WireGuard/NetworkManager cleanup and OVN coexistence hardening were completed in [`2026-12-23-network-cleanup-and-nm-hardening`](changes/archive/2026-12-23-network-cleanup-and-nm-hardening/tasks.md).

---

## High Priority

- [x] **GitHub README & living Mermaid architecture diagrams** — replace the placeholder `README.md` with a polished, GitHub-native overview embedding 4 focused Mermaid diagrams (multi-site OVN/OVN-IC network fabric, ingress & split-horizon DNS flow, workloads/services topology, and IaC/CI-CD workflow), reference tables, and a living-documentation rule in `AGENTS.md` + `openspec/config.yaml` so architecture changes keep diagrams in sync. *(Completed in [`2026-12-23-readme-and-architecture-diagrams`](changes/archive/2026-12-23-readme-and-architecture-diagrams/tasks.md).)*
- [x] **Hypervisor OOB audit, universal Ethernet/USB DHCP resilience & `powertop` fix** — physical forensic audit of `co-axm1-hv-01`'s `RX: 0` outage after `GL-MT6000` reboot, permanent root-cause fix in `roles/incus_server/`, universal auto-DHCP (infinite retry + link-local fallback) on every physical Ethernet and USB network/tethering interface (without affecting OVN/OVS/`wg-ovn`), primary uplink route-metric pin (`100` vs fallback `600`), bare-metal NIC/USB runtime-PM protection, and fault-injection/reboot tests. *(Completed in [`2026-12-23-hypervisor-oob-dhcp-resilience`](changes/archive/2026-12-23-hypervisor-oob-dhcp-resilience/tasks.md).)*
- [x] **Expose `co-axm1` Caddy (`80`/`443`) to the home LAN** — add chained native `incus_network_forward` rules (`192.168.8.10:80/443` → `10.240.0.242:80/443` → `10.0.5.10:80/443`, TCP+UDP) and update `customDNS.mapping` in `ansible/playbooks/templates/blocky/config.yml.j2` (split-horizon: `dns-home`/`dns-vpn` → `192.168.8.10`, `dns-lab` → `10.0.5.10`). *(Completed in [`2026-12-23-expose-co-axm1-caddy-lan`](changes/archive/2026-12-23-expose-co-axm1-caddy-lan/tasks.md).)*

## Networking, DNS & OVN

- [ ] **Distributed Incus OVN Network ACLs for homelab hardening** — design and deploy stateful micro-segmentation across `co-axm1` and `de-fsn1` for overall homelab hardening, replacing the removed `security.port_isolation` flags and legacy `cube-server/acls/` module (and pairing with Zot registry peering validation below). *(Origin: `linux-bridge-2-ovn`)*
- [x] **Enforce Blocky DNS usage on `de-fsn1` (`vps-hetzner`) instances** — deployed `de-fsn1-dns-lab` (`dns-hetzner`, `10.0.254.5`) and set `dns.nameservers = "10.0.254.5"` on `dmz`, `management`, and `trusted`. *(Completed in [`2026-12-23-fix-termix-oidc`](changes/archive/2026-12-23-fix-termix-oidc/tasks.md).)*
- [ ] **HA VPN with device ad-blocking & scalable WireGuard-based FOSS VPN research** — research FOSS WireGuard-based VPN solutions that are easier to scale than Headscale (currently `de-fsn1-vpn`), implement a highly available VPN supporting ad-blocking on client devices, and revisit `co-axm1-dns-vpn`'s Blocky `customDNS.mapping` target (`blocky_reverse_proxy_target`).
- [x] **Re-validate Zot registry networking (port `:5000` workaround)** — unified all callers on canonical HTTPS `registry.baremetalcloud.org` (`:443`) and removed Caddy's redundant `:5000` listener. *(Completed in [`2026-12-23-zot-registry-overhaul`](changes/archive/2026-12-23-zot-registry-overhaul/tasks.md).)*
- [ ] **Evaluate independent FOSS Let's Encrypt DNS-01 (Cloudflare) certificate issuer vs. Caddy SPOF** — research a standalone FOSS ACME DNS-01 issuer/broker (using Cloudflare DNS challenge) so independent services can request certificates directly without depending on Caddy, and weigh its operational overhead against keeping Caddy as the central TLS issuer.
- [ ] **Re-create the rescue WireGuard VPN properly** — design a clean, declarative replacement for the retired `vpn-gateway` `wg_admin` and untracked `wg_rescue` tunnels. *(Origin: `linux-bridge-2-ovn`, `network-cleanup-and-nm-hardening`)*
- [ ] **Integrate the GL.iNet router (`192.168.8.1`)** — make it reachable from Termix, manageable via Ansible (avoiding manual LuCI-only edits), and attached to the rescue WireGuard VPN. *(Origin: `linux-bridge-2-ovn`)*
- [ ] **Add hypervisors to Termix with consistent management IPs** — assign/designate a consistent IP address on both hypervisors (`co-axm1-hv-01`, `de-fsn1-hv-01`) that `bastion`, `automation`, and `termix` can all reach cleanly, and register both hypervisors in Termix.
- [x] **Rename `co-axm1` `reverse_proxy` network to `dmz`** — match `de-fsn1` (`vps-hetzner`) naming and move cross-site edge peering (`edge-proxy`) onto the standard `ovn-ic` integration (`ovn-ic-peer` remains active for `dns-mgmt`, `monitoring-mgmt`, `torrent-mgmt`, and `untrusted-mgmt`). *(Completed in [`2026-12-23-rename-co-axm1-reverse-proxy-to-dmz`](changes/archive/2026-12-23-rename-co-axm1-reverse-proxy-to-dmz/tasks.md).)*
- [ ] **Renumber/migrate networks to a clearer subnet allocation scheme** — replace confusing `2xx` ranges (such as `10.0.251.0/24`–`10.0.254.0/24` and `10.24x.0.0/24`) with a cleaner scheme across both sites. *(Origin: `linux-bridge-2-ovn`)*
- [ ] **Add local DNS resolution in Blocky for canonical server hostnames** — resolve `<hostname>.baremetalcloud.org` entries matching the naming schema. *(Origin: `linux-bridge-2-ovn`)*
- [ ] **Fix stale DNS server IP in `ansible/playbooks/torrent.yml:35`** — update `dns: ['10.0.2.3']` to `10.0.2.5`. *(Origin: `network-cleanup-and-nm-hardening`)*
- [ ] **DNS-specific assertions** — add automated verification confirming Blocky ad-blocking actually blocks denylisted domains, hosts/containers cannot bypass homelab DNS to query external DNS resolvers directly, and split-horizon records resolve as expected.

## Security, Access & Environments

- [ ] **Refactor Incus projects (`production`, `research-and-development`, `testing`)** — migrate live instances from `default` into `production`, create `research-and-development` for disposable experimentation/breakage, and create `testing` as a full mirror of the homelab for pre-production validation. Enforce strict AI-agent access boundaries:
  - **`production`**: zero direct agent access (changes arrive strictly via Ansible and OpenTofu; nothing manual allowed).
  - **`research-and-development`**: full unrestricted agent access with permissions explicitly provisioned.
  - **`testing`**: read-only agent access. *(Origin: `linux-bridge-2-ovn`)*
- [ ] **Improve and harden Keycloak deployment** — harden configuration, enable passkey (WebAuthn) support, and create/apply a custom theme.
- [ ] **Migrate all encrypted Ansible variables to per-host vault files** — move every inline `!vault` variable out of `group_vars/all.yml`, playbooks (e.g., `reverse_proxy.yml`), and shared files into `host_vars/<host>/vault.yml`.
- [ ] **Evaluate a FOSS, no-paywall secret manager to reduce Ansible Vault reliance** — research self-hosted, truly open-source secret managers (e.g., OpenBao, Infisical CE, or similar — zero paywalls, no Kubernetes) to centralize runtime and automation secrets.
- [ ] **Security audit & credential rotation** — analyze and rotate Incus TLS certificates, Ansible Vault passwords, and automation/CI-pipeline SSH keys and secrets. *(Origin: `linux-bridge-2-ovn`)*
- [ ] **Implement FOSS security, vulnerability, secret & static-analysis scanning with alerting** — integrate a no-paywall FOSS toolset (e.g., Trivy, Gitleaks, Semgrep/Checkov/KICS, DefectDojo) into the repo and Woodpecker CI pipeline to scan container images, system container images, secrets, and IaC/repo code, with webhook support to open GitHub issues and/or send alerts on findings.
- [ ] **Harden the Ansible automation user** — ensure passwordless `sudo` while enforcing that only the exact SSH public keys declared in the repository are authorized (`exclusive`). *(Origin: `linux-bridge-2-ovn`)*

## Ansible, Automation & Cleanup

- [ ] **Epic unified `ansible/playbooks/site.yml` playbook** — consolidate all role-based playbooks (including `wireguard_underlay.yml`, `ovn_ic.yml`, `base.yml`, `hypervisor.yml`, and all service playbooks) into a cohesive, idempotent, end-to-end `site.yml`. *(Origin: `network-cleanup-and-nm-hardening`)*
- [ ] **Deploy a bastion host on `de-fsn1` (`vps-hetzner`)** — stand up a second bastion container on Hetzner `management` so OpenTofu/Ansible maintenance on `co-axm1-bastion` (or a `co-axm1` outage) never blocks remote operations.
- [ ] **Silence Ansible interpreter/deprecation warnings fleet-wide** — pin `interpreter_python` across inventory/`ansible.cfg` and eliminate recurring `discovered_interpreter_python` and callback deprecation warnings (e.g., `oneline` in ansible-core 2.23). *(Origin: `linux-bridge-2-ovn`)*
- [ ] **Replace all Ansible `wait_for` / `pause` sleeps with proper readiness checks and timeouts** — audit playbooks and roles for blind sleeps or coarse waits and replace them with explicit health/readiness probes (e.g., `uri` / `wait_for` retries with bounded timeouts and clear failure messages).
- [ ] **Remove disposable `ovn-test` containers** — delete `ovn-test-co` (`co-axm1-hv-01`) and `ovn-test-de` (`de-fsn1-hv-01`), plus `ovn-smoke` if no longer needed for smoke testing. *(Origin: `linux-bridge-2-ovn`)*

## OS, Performance & Observability

- [ ] **Apply canonical hostname naming schema across every server** — set hostnames to match the naming schema and adjust bash prompts accordingly. *(Origin: `linux-bridge-2-ovn`)*
- [ ] **Trim systemd services in system containers** — audit running units, disable/remove unnecessary services, and update cloud-init templates accordingly. *(Origin: `linux-bridge-2-ovn`)*
- [ ] **Review and optimize `tmpfs` mounts in system containers** — move ephemeral/disposable mountpoints to RAM (`tmpfs`) to improve performance safely. *(Origin: `linux-bridge-2-ovn`)*
- [ ] **Enable ZRAM on both hypervisors** (`co-axm1-hv-01`, `de-fsn1-hv-01`) with safe, conservative defaults. *(Origin: `linux-bridge-2-ovn`)*
- [x] **Evaluate `powertop` on `co-axm1-hv-01`** — confirmed `powertop --auto-tune` caused the `RTL8125`/`r8169` runtime-PM wedge after router reboot; removed from `ansible/playbooks/hypervisor.yml` and stopped/disabled in `roles/incus_server/`. *(Completed in [`2026-12-23-hypervisor-oob-dhcp-resilience`](changes/archive/2026-12-23-hypervisor-oob-dhcp-resilience/tasks.md).)*
- [ ] **Safe low-power tuning on `co-axm1-hv-01` (ASPM/CPU governor) without NIC runtime PM** — apply safe power-saving adjustments while keeping PCIe Ethernet/USB network devices at `power/control=on`. *(Origin: `network-cleanup-and-nm-hardening`, `hypervisor-oob-dhcp-resilience`)*
- [x] **Ensure `journalctl` captures logs from containers** — mounted `/var/log/journal` on `tmpfs:` across all 19 containers with `Storage=persistent`, `SplitMode=uid`, `SystemMaxUse=100M`, `journalctl --flush`, and explicit `log_driver: journald`. *(Completed in [`2026-12-23-fix-quadlet-journald-logging`](changes/archive/2026-12-23-fix-quadlet-journald-logging/tasks.md).)*
- [ ] **Refactor Caddy logs to volatile `tmpfs` with `logrotate`** — move `/var/log/caddy` to a capped `tmpfs:` mount (zero NVMe writes) paired with a `logrotate` retention policy so logs stay bounded in RAM, and add missing `/tmp` + `/var/tmp` `tmpfs:` mounts to `de-fsn1` `vpn.tofu` and `reverse-proxy.tofu`.
- [ ] **Expose a dedicated read-only Caddy `/metrics` port** — expose Prometheus metrics on a separate read-only listener on both proxies (`co-axm1-proxy`, `de-fsn1-proxy`) since the Admin API is now locked to `127.0.0.1:2019`.
- [ ] **Review CPU and RAM limits on both hypervisors (`de-fsn1` and `co-axm1`) + rename `monitoring` containers** — eliminate `de-fsn1` memory overcommit (`8.93 GiB` assigned on `8 GiB` host), right-size `co-axm1` (`86 GiB` assigned on `96 GiB` host), cap `tmpfs:` `size=` values, audit `cloud-init`, and recreate `monitoring` as `co-axm1-mon` / `de-fsn1-mon`. *(In proposal: `openspec/changes/right-size-limits-and-rename-mon`)*
- [ ] **Overhaul and harden systemd Quadlet usage & permissions** — audit and improve `roles/quadlet_service` across the fleet, including proper `.image` / `.volume` Quadlet units, container logging integration (`journald` / log drivers), reliable restart/reload semantics (e.g., avoid unconditional restarts on every Ansible run), auditing **all** file/directory permissions assigned by Quadlet units to be least-privilege/safe (replacing the unsafe `default_bind_mount_mode: '0777'` + `default_bind_mount_recurse: 'true'` defaults in `roles/quadlet_service/defaults/main.yml`), and coordinating with the XDG `~/.config` migration from `/var`.
- [x] **Audit and enforce automatic Quadlet upgrades (`podman-auto-update`) fleet-wide** — identified disabled timer + stale `:443` URL on `remote`, enabled user-scope `podman-auto-update.timer` (`04:00` + `2h` jitter) via `roles/podman/` with native `systemd_service` verification, verified `AutoUpdate=` via `roles/quadlet_service/tasks/verify.yml`, routed non-bootstrap images through Zot, pinned `postgres:19`, and verified canary `remote` updated cleanly. *(Completed in [`2026-12-23-quadlet-auto-update-audit`](changes/archive/2026-12-23-quadlet-auto-update-audit/tasks.md).)*
- [ ] **Refactor Immich to native Quadlet/systemd dependencies** — replace implicit startup order with explicit systemd `Requires=` / `After=` dependencies (database, Redis/Valkey, ML worker) and Ansible readiness assertions so Immich never starts before its dependencies are healthy (or evaluate alternatives if Quadlet conversion proves unreliable).
- [ ] **Deploy a FOSS software-release notification tool** — notify when upstream container images or homelab software publish major releases or security fixes (e.g., DIUN, Renovate, or a lightweight self-hosted FOSS release watcher — no Kubernetes).
- [ ] **Deploy Garage S3-compatible distributed object storage (no Kubernetes, no paywalls)** — AGPL-3.0, single Rust binary across `co-axm1` and `de-fsn1` as the unified S3 backend for logs, metrics, traces, and backups (note: `rf=2` gives read HA across 2 sites, while full write HA during a single-site outage requires a 3rd zone/node with `rf=3`).
- [ ] **Re-deploy zero-paywall observability stack (metrics, logs, traces, Perses)** — replace stale `monitoring.yml` targets (`192.168.8.4`, old proxy hostnames, localhost-only Caddy `:2019`) with **Prometheus + Thanos** (Apache-2.0, Garage S3 backend) + **OpenTelemetry Collector** (Apache-2.0) + logs/traces storage + **Perses** (CNCF Apache-2.0, dashboards-as-code, zero paywalls). *(Origin: `linux-bridge-2-ovn`)*

## Applications & Storage

- [ ] **Migrate container databases to a single HA distributed datastore** — consolidate databases across `co-axm1` and `de-fsn1`. *(Origin: `linux-bridge-2-ovn`)*
- [ ] **Audit deployed services for shared-storage-free multi-AZ HA replication** — evaluate every homelab service to identify which ones can be replicated across `co-axm1` and `de-fsn1` behind local-first Caddy failover without requiring shared storage (following the Zot `sync` active-active pattern). Include database-backed services, noting their dependency on the **HA distributed datastore** epic above.
- [ ] **Migrate the current note management service (Trilium)** — evaluate and migrate to a better replacement. *(Origin: `linux-bridge-2-ovn`)*
- [x] **Review and improve Zot registry deployment** — unified on `:443`, fixed secret perms (`0600`/`0640`), removed hardcoded `htpass.j2` hash, moved inline `!vault` sync creds into per-host vaults, enabled `scrub` and Keycloak OIDC, persisted Podman credentials in `~/.config/containers/auth.json` for `bmc`, and audited retention/backups. *(Completed in [`2026-12-23-zot-registry-overhaul`](changes/archive/2026-12-23-zot-registry-overhaul/tasks.md).)*
- [x] **Multi-AZ Zot registry HA via `sync` (no Kubernetes)** — deployed peer Zot container `de-fsn1-reg` (`10.0.254.13`) with local storage, deadlock-free peer `sync` (`onDemand: false`, `pollInterval: "5m"`), and local-first Caddy failover (`lb_policy first`, `health_status 401`) on both sites. *(Completed in [`2026-12-23-zot-registry-overhaul`](changes/archive/2026-12-23-zot-registry-overhaul/tasks.md).)*
- [ ] **Enable Zot `metrics` extension (Prometheus)** — expose Zot's built-in Prometheus `/metrics` endpoint (pull/push counts, repo/storage sizes, CVE stats) and scrape it once Grafana/Prometheus is re-deployed.
- [ ] **Enable Zot `events` / webhooks and integrate with Woodpecker CI** — emit Zot push/pull/delete events to Woodpecker CI so new image builds can automatically trigger downstream deploys/notifications.
- [ ] **Publish `caddy-bmc` to a public registry (break Caddy ↔ Zot chicken-and-egg)** — move custom Caddy bootstrap image to `ghcr.io` (or build locally on proxy nodes) so Caddy never depends on private Zot auth/availability.
- [ ] **Migrate service configuration files from `/var` to XDG `~/.config`** — audit all playbooks storing config files under `/var/*` (e.g., `/var/zot`, `/var/blocky`, etc.) and migrate them to XDG-compliant `~/.config/<service>` directories (keeping mutable data/caches/blobs in appropriate data paths).
- [ ] **Remove Last.fm configuration from Navidrome and request account removal** — drop Last.fm API credentials/integration from Navidrome (`co-axm1-media`) and request account deletion with Last.fm (now charges for API usage).

---

## Retained Architectural Notes

- **`br_netfilter` (keep):** Likely required for MAC filtering — keep `br_netfilter` loaded in `incus_server/tasks/modprobe.yml` (verify `bridge-nf-call-*` sysctl state only; do not remove). *(Origin: `network-cleanup-and-nm-hardening`)*
