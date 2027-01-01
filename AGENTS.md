# AGENTS.md

Lean, vendor-neutral context for AI coding agents working in this homelab repository.

## Overview
Hybrid homelab Infrastructure-as-Code split across two independent **Incus** deployments:
- **`co-axm1`** (`cube-server`, Armenia/Quindío CO, on-prem; hypervisor `co-axm1-hv-01` at `192.168.8.10`, Incus remote `cube`, subnets `10.0.0.0/21` / `10.0.x.0/24`) — local workloads.
- **`de-fsn1`** (`vps-hetzner`, Falkenstein DE, cloud; hypervisor `de-fsn1-hv-01` at `46.224.174.85`, Incus remote `hetzner-vps`, subnets `10.0.251.0/22` / `10.0.25x.0/24`) — public-facing and cloud workloads.

## Repository Layout
- `infra/environments/cube-server/` — OpenTofu (`.tofu`) config for local Incus networks, ACLs, storage, cloud-init, and system containers.
- `infra/environments/vps-hetzner/` — OpenTofu config for the VPS Incus deployment.
- `ansible/` — Playbooks (`ansible/playbooks/site.yml` + per-stack playbooks), templates, inventory (`ansible/inventory/production/hosts.yaml`), roles, and vendored collections.
- `.woodpecker/` — Woodpecker CI/CD pipelines.
- `scripts/` — Standalone helper scripts.

## Critical Safety Rules
1. **Work on feature branches, never push unverified changes to `main`.** Woodpecker auto-deploys from `main` (e.g., `.woodpecker/deploy-site.yml` runs on push to `main` and daily at `03:00`).
2. **Never break out-of-band hypervisor access.** Keep direct host access (`192.168.8.10` / Hetzner public IP) independent of overlay networks, VPNs, or reverse-proxy changes.
3. **Prefer zero-reinstall, parallel migrations.** When changing networks or core services, stand up the new stack alongside existing bridges/services and migrate one low-risk container at a time.
4. **Never commit plaintext secrets or unencrypted vault files.** Keep credentials in Ansible Vault / environment variables / CI secrets.
5. **Do not modify unrelated dirty files** without asking (check `git status` first).
6. **Check all existing port bindings before touching hypervisor ports.** Search all `type = "proxy"`, `listen`, `connect`, and service port definitions across `infra/` and `ansible/` (without truncating results) before choosing or changing any host-level port. Never assume a port range is free (e.g., `hetzner-hypervisor` already proxies `51820–51823/udp` to `vpn-gateway`).

## Architecture Constraints
- **No Kubernetes.** Do not propose or deploy Kubernetes (including k3s, microk8s, or k0s).
- **Prefer FOSS (no paywalls).** Choose free and open-source software over proprietary options by default with a hard constraint of **no paywalls**, allowing pragmatic exceptions where justified (e.g., Google Antigravity, Cloudflare DNS).
- **High Availability pattern.** When HA is desired, implement it using **Caddy** and **Podman** containers distributed across **Incus** servers.
- **Avoid Docker Hub / Docker Registry.** Prefer the homelab Zot registry, then `ghcr.io`, `quay.io`, or other OCI registries; treat Docker Hub as an absolute last resort.
- **No Docker — Podman Quadlets only.** Applications and services that exclusively require Docker are banned; the container stack is **Podman** (FOSS, cloud-native). If a service documents Docker or Docker Compose (e.g., Immich), convert it into native **systemd Quadlets**; if it proves too complex or unreliable as Quadlets, discard it and pick an alternative.
- **Public bootstrap images.** Critical bootstrap services (such as **Caddy** and **Zot**) must be pullable from public registries without depending on the private registry or each other (avoid chicken-and-egg deadlocks).
- **Independent DNS servers.** Every Blocky DNS server (`dns-home`, `dns-vpn`, `dns-homelab`, `dns-hetzner`) MUST stay independent and resolve via itself (`127.0.0.1`, forwarding externally) so no DNS server becomes a single point of failure for another. Declarative `/etc/hosts` overrides are permitted **only** on LAN/VPN-facing DNS servers (e.g., `co-axm1-dns-home`, `co-axm1-dns-vpn`) to reach internal OVN services (like `registry.baremetalcloud.org` → `10.0.5.10`) without altering client-facing `customDNS.mapping`.
- **IaC as single source of truth (zero drift).** All persistent infrastructure, OS, network, container, service, and cluster configuration (e.g., node peering, layout, buckets, DB roles, DNS/ACL rules) MUST be declared in **OpenTofu** (`infra/`) or **Ansible** (`ansible/`), following best practices and preferring native providers, modules, and APIs (e.g., `ansible.builtin.uri`) over CLI wrappers. Manual commands given to the operator are strictly limited to (1) running Ansible playbooks/linters, (2) running OpenTofu workflows (`validate`/`plan`/`apply`), and (3) read-only troubleshooting/diagnostics — never persistent manual state mutations. If an emergency live recovery command is strictly unavoidable during troubleshooting, immediately follow it in the same change with the IaC fix and/or a drift-detecting assertion (`tasks/verify.yml`, `post_tasks:`).
- **Cloudflare DNS-only (no proxy).** All public Cloudflare DNS records MUST be **DNS-only (grey cloud)** — Cloudflare Proxy (orange cloud) is forbidden. **Caddy** (with OWASP Coraza WAF) is the sole reverse proxy in this homelab.

## Key Conventions
- **Ansible**: `ansible.cfg` configures `inventory = ansible/inventory/production`, `roles_path = ansible/roles:./`, and `collections_path = ansible/ansible_collections:./:/usr/share/ansible/collections`. Collections are listed in `requirements.yml`. Name tasks declaratively after their desired state (e.g., `Ensure <thing> is installed/present/running`), not imperative actions (avoid `Install ...`, `Create ...`, `Restart ...`).
- **OpenTofu**: Uses `lxc/incus` provider (`version = "1.2.1"`). Keep `cube-server` and `vps-hetzner` subnets non-overlapping. State lives on the bastion host (not accessible from `code-server`), so skip `tofu plan`/`apply` here. **Always read actual Incus container/instance names from OpenTofu** (`infra/environments/*/`), not from Ansible inventory hostnames (e.g., Ansible `co-axm1-dns-lab` is Incus `dns-homelab`).
- **Networking**: When stacking OVN (Geneve) over WireGuard, account for encapsulation overhead (`bridge.mtu = "1360"` for `wg-ovn` MTU `1420`). Always set `ipv4.nat = true` on `type = "ovn"` networks behind a bridged `ovn-uplink` (Incus's `pstrt.ovn-uplink` only masquerades the uplink subnet, not `ipv4.routes`; OVN scopes SNAT strictly to `outport == "incus-net*-lr-lrp-ext"`, preserving native source IPs across OVN-IC transit switches), and keep each OVN subnet in `ovn-uplink`'s `ipv4.routes` so hypervisors retain inbound routes from legacy bridges. On `nic_ovn` instance NICs, omit `security.port_isolation` (use OVN ACLs instead) and omit `ipv6.address = "none"` (set it on the OVN network instead — Incus rejects disabling IP allocation on only one protocol per OVN NIC). Preserve Debian's `/etc/openvswitch/system-id.conf` as the authoritative OVS `system-id`, and do not declare default `network.ovn.northbound_connection` via `incus_server`. **OVN isolates hypervisor hosts from tenant OVN subnets** — always run `dig`/`curl`/`ping` probes targeting OVN instance IPs from inside an OVN container (`incus exec <instance> -- ...`), never directly from the hypervisor host.
- **Linting**: Let `.ansible-lint` (`profile: production`, `strict: true`) enforce Ansible style rules rather than duplicating style checklists here.
- **Commit Messages**: End every commit subject line with a single descriptive emoji summarizing the change (e.g., `Add ZRAM config to hypervisors 🧠`). When an AI agent materially authored or co-authored the commit, include a blank line followed by a verified `Co-authored-by:` trailer (never invent an unverified email, as GitHub maps emails to real accounts). For Gemini / Antigravity sessions, use the verified Google account: `Co-authored-by: Gemini <200291788+gemini-code-assist@users.noreply.github.com>` (no separate official Antigravity GitHub account exists).
- **Ansible Verification Convention**: Roles managing critical infrastructure should include a read-only `tasks/verify.yml` imported from `tasks/main.yml` with `tags: [verify]` and `when: not ansible_check_mode` (runs automatically on every apply; run standalone via `--tags verify` or bypass via `--skip-tags verify`). Prefer native modules (`systemd_service`, `service_facts`, `stat`, `slurp`, `getent`, `uri`, `wait_for`, `setup`, `file`, `lineinfile`) over shelling out — especially for `systemd --user`, where `become_user:` strips `XDG_RUNTIME_DIR` and `ansible.builtin.systemd_service` (`scope: user`) handles it natively. `ansible.builtin.command` / `shell` is a **highly discouraged last resort** (acceptable only where no native module exists, e.g., `loginctl enable-linger`): always add a brief justification, use list-form `argv:`, set `changed_when: false` and `check_mode: false` on read-only checks (or `creates:` on mutating ones), and **never** use `failed_when: false` without including `.stderr` in the assertion's `fail_msg`. Put cross-host assertions in playbook `post_tasks:` (`run_once: true`) after all hosts converge.
- **Role-Owned Ansible Implementations**: Keep every Ansible task, template, handler, and `tasks/verify.yml` assertion inside its **owning role** — do **not** create standalone single-purpose playbooks/roles for cross-cutting patches (e.g., NetworkManager coexistence and hygiene checks for `wg-ovn` belong in `roles/wireguard_underlay`, OVN/OVS/Geneve/Incus NM rules belong in `roles/ovn_ic`, and container baseline checks belong in `roles/base`). Playbooks exist only to orchestrate roles, converging toward a unified `site.yml`. **Never suggest running the full `ansible/playbooks/site.yml` from `bastion`** — it is too large and slow; run only the playbook(s) for the current change plus any directly affected playbooks (using `--limit` where appropriate).

## Validation Commands
Run only the checks relevant to what you changed (do not apply live infra changes without explicit approval):
```bash
# Ansible
ansible-lint ansible/playbooks/
ansible-playbook --syntax-check ansible/playbooks/site.yml
ansible-playbook --check --diff ansible/playbooks/<playbook>.yml

# OpenTofu (syntax/schema only — state lives on bastion, so run plan/apply there)
tofu -chdir=infra/environments/cube-server validate
tofu -chdir=infra/environments/vps-hetzner validate
```

## Change Workflow
For multi-step architectural changes (e.g., migrations, networking redesigns), plan first in plain Markdown specs (e.g., `openspec/`) before editing production configs or playbooks. Track pending future proposals and follow-up tasks in `openspec/ROADMAP.md`.

- **Architecture Diagrams (`README.md`) — Mandatory Pre-PR / Pre-Archive Gate**: Any commit, archive, or PR that alters networks, subnets, OVN peerings, `incus_network_forward` rules, hypervisors, containers, deployed services, public/internal DNS routing, or CI/CD workflows MUST update **every** affected section of `README.md` in the same change. Before archiving an OpenSpec change or opening a PR, you MUST run `python3 scripts/check_readme_sync.py` and explicitly verify all 7 README surfaces (never assume a previous commit covered them):
  1. `Architecture at a Glance` table (including all workload subnet CIDRs per site).
  2. Section 1 Mermaid diagram (`Multi-Site Network & OVN-IC Fabric`: all subnets, `ovn-ic` links, and local `incus_network_peer` edges from `infra/environments/*/ovn.tofu`).
  3. Section 2 Mermaid diagram (`Ingress & Split-Horizon DNS Flow`: Caddy proxies, Blocky DNS servers, Cloudflare DNS-only policy, and exposed HTTPS endpoints such as `registry.baremetalcloud.org` and `s3.baremetalcloud.org`).
  4. Section 3 Mermaid diagram (`Workloads & Services Topology`: every tier/subnet and container with its services).
  5. Section 4 Mermaid diagram (`IaC & CI/CD Delivery Workflow`: exact managed host count matching `ansible/inventory/production/hosts.yaml`).
  6. `Networks & Subnets` and `Active Containers & Services` tables (no stale `Phase 1`/pending labels once deployed).
  7. `Active incus_network_forward Rules` table.
  Non-architectural edits (internal logic, comments, patch bumps) do not require diagram updates.
- **Reusable Helper Scripts (`scripts/`)**: `scripts/` is strictly for **agent-internal** reusable helpers (Python, Bash, Node.js, etc.) for **any** code the agent needs to run inside its own environment (discovery, linting, static checks, audits, bulk edits, parsing, etc.) — to avoid regenerating inline multi-line `python3 -c` / `bash -c` / `node -e` snippets that bloat context and cost. Always check `scripts/` first (e.g., `check_yaml_format.py`, `check_registry_refs.sh`), reuse or extend what exists, or save a new executable, self-contained, zero-secret helper there. Do **not** create scripts in `scripts/` for the user to run on hypervisors or containers; real infrastructure assertions belong in **Ansible** (`tasks/verify.yml`, `post_tasks:`) and **OpenTofu** (short one-off code blocks in chat are fine for targeted manual debugging).
