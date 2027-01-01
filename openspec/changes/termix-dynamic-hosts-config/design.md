## Context

Termix runs as a rootless Podman Quadlet on `de-fsn1-remote` (`10.0.251.10`) under user `bmc`, using `ghcr/termix-ssh/termix:latest` with `termix_data:/app/data:z`. The **Hosts Config** plugin is already installed in Termix UI and supports polling a YAML file mounted outside `/app/data` via `TERMIX_HOSTS_CONFIG`.

Termix's logged-in owner username is `"Mateo Estrada Ramírez"` (exact UTF-8 string from Termix account settings and logs, authenticated externally via Keycloak).

## Goals / Non-Goals

**Goals:**
- Single source of truth: every managed host in `ansible/inventory/production/hosts.yaml` (22 hosts) appears in Termix automatically.
- Zero plaintext secrets in git or inside `hosts.yaml`.
- Dedicated, tool-agnostic SSH keypair (`remote_access_ed25519`) isolated from Ansible/Woodpecker CI keys.
- Clean least-privilege bind mount (`0700` dir, `0600` private key, mounted `:ro,z` outside `/app/data`).
- Self-connection for `de-fsn1-remote` via `host.containers.internal:22`.

**Non-Goals:**
- Migrating Termix's database from SQLite to PostgreSQL (tracked separately in `openspec/ROADMAP.md`, no dependencies).
- Deploying a second Termix instance on `co-axm1` (tracked separately in `openspec/ROADMAP.md`, depends on POSIX shared storage for `/app/data` or native Termix multi-node support).
- Adding unmanaged devices (e.g., `GL-MT6000` router at `192.168.8.1`).
- Adding `share:` rules in `hosts.yaml`.

## Decisions

### 1. Mount config and key outside `/app/data` at `/config:ro,z`
Termix's Hosts Config plugin forbids reading files from `/app/data`. We store both `hosts.yaml` and `remote_access_ed25519` in `/home/{{ container_user }}/.config/termix` (XDG-compliant, `mode: '0700'`, `recurse: false` to override `quadlet_service`'s insecure `0777` default) and mount it read-only to `/config:ro,z`.

### 2. Generate `remote_access_ed25519` idempotently on `de-fsn1-remote`
- Avoids storing a private key in git or Ansible Vault.
- `community.crypto` is not in `requirements.yml`, so we invoke `ssh-keygen` with list-form `argv:` and `creates:` for strict idempotency.
- Because the rootless Podman Quadlet runs container UID `0` mapped to host user `bmc`, a host-owned `0600` private key (`bmc:bmc`) is readable directly by Termix inside the container.
- Only the `.pub` file is read by `ansible/playbooks/base.yml` (`delegate_to: de-fsn1-remote`, `run_once: true`) and distributed **strictly to `bmc`** across `hosts: all` using `ansible.posix.authorized_key` (`exclusive: false` so existing admin/CI keys are untouched until all keys are declared in Ansible). `remote.yml` does **not** push SSH keys to other hosts.

### 3. Dynamic folder & host generation from Ansible inventory
`hosts.yaml.j2` iterates `groups['all'] | sort` and maps each host to its primary functional group using a deterministic priority table (`hypervisors` → `Hypervisors`, `bastions` → `Bastions`, `remote_access_servers` → `Remote Access`, etc.), producing folders like `co-axm1 / Data` and `de-fsn1 / Reverse Proxy`.

- `id` and `name`: exact Ansible inventory hostname (`co-axm1-db-01`, `de-fsn1-remote`, etc.).
- `ip`: `host.containers.internal` when `host == inventory_hostname` (`de-fsn1-remote`); otherwise `hostvars[host].ansible_host`.
- `port`: `22` everywhere.
- `username`: `bmc` (explicitly pinned everywhere; `remote_access_ed25519` is authorized **only** for `bmc`, never `ansible` or `root`).
- `authType`: `key`, `key: { file: /config/remote_access_ed25519 }`.
- `strict: true`, `owner: "Mateo Estrada Ramírez"`.

### 4. SSH Key Audit & Target Key-to-User Matrix (Why `exclusive: true` Is Deferred)
**Currently declared in repo / IaC:**
- `ssh_public_key` (OpenTofu `.tfvars` on `bastion`, not in repo) → pushed via `cloud-init/generic.yml.tftpl` to `bmc` and `ansible` on system containers.
- `ssh_automation_key` (OpenTofu `.tfvars` on `bastion`, not in repo) → pushed via `cloud-init/generic.yml.tftpl` to `bmc` and `ansible` on system containers.
- `ansible/playbooks/files/woodpecker/woodpecker-deploy-key.pub` → pushed via `ansible/playbooks/base.yml` to `ansible` on all 22 hosts (`exclusive: false`). Used by all 9 `.woodpecker/*.yaml`/`.yml` pipelines via CI secret `SSH_PRIVATE_KEY` (written to `~/.ssh/id_rsa`).
- `remote_access_ed25519.pub` → generated on `de-fsn1-remote` (`remote.yml`) and pushed via `ansible/playbooks/base.yml` (`tags: [ssh-keys]`) to `bmc` only on all 22 hosts (`exclusive: false`).
- Hypervisors (`co-axm1-hv-01`, `de-fsn1-hv-01`) are not provisioned via `cloud-init/generic.yml.tftpl`, so their existing `authorized_keys` are not yet declared in IaC.

**Target least-privilege separation (before enabling `exclusive: true` in `base.yml`):**
- **Personal admin key** (separate from GitHub!) → `bmc` (and `ansible`/`root` only if explicitly desired; `PermitRootLogin no` is already set in `99-homelab.conf`).
- **Bastion Ansible key** (dedicated to `bastion` automation) → `ansible` **only**.
- **Woodpecker CI/CD key** (keep separate from bastion so either can be rotated independently!) → `ansible` **only**.
- **Remote-access key** (`remote_access_ed25519`, Termix) → `bmc` **only**.
- **Prune `exclusive: true`** in `base.yml` **only after** all four `.pub` keys are committed/declared in `ansible/playbooks/files/ssh/` (public keys are safe to commit!) and verified live on hypervisors and containers.

## Risks / Trade-offs

- **Existing manual hosts in Termix:** With `strict: true`, manual host edits/imports in the UI are blocked. Existing manual hosts keep working until cleaned up or replaced, while Ansible-managed hosts are keyed by stable `id`.
- **Single-node key lifecycle:** If `de-fsn1-remote` is destroyed and recreated, a new `remote_access_ed25519` keypair is generated automatically and re-authorized across `all` on the next `remote.yml` run.
- **No HA yet:** Termix remains single-instance on `de-fsn1-remote` until PostgreSQL migration and `/app/data` sharing are implemented.
