## Why

Termix (`de-fsn1-remote`) currently manages its SSH hosts manually in SQLite through the web UI. Adding, moving, or renaming hosts in `ansible/inventory/production/hosts.yaml` creates immediate drift, and Termix currently shares/stores SSH credentials manually inside its UI rather than using a dedicated, least-privilege, tool-agnostic remote-access key managed as Infrastructure as Code.

Termix's **Hosts Config** plugin (`https://docs.termix.site/plugins/hosts-config/`) natively loads a declarative `version: 1` YAML file mounted read-only outside `/app/data` and polls it automatically for atomic updates.

## What Changes

- **Dynamic Termix hosts configuration (`hosts.yaml.j2`)**: Render a `version: 1` `hosts.yaml` dynamically from `ansible/inventory/production/hosts.yaml` containing all 22 managed hosts (no unmanaged devices like the router), grouped into `site / group` folders (`co-axm1 / ...`, `de-fsn1 / ...`).
- **Self-reference gateway for Termix container**: Render `de-fsn1-remote` with `ip: host.containers.internal` and `port: 22` so Termix can SSH into its own container host through Podman's host gateway.
- **Strict zero-drift mode**: Set `strict: true` and `owner: "Mateo Estrada Ramírez"` with no `share:` rules.
- **Tool-agnostic remote-access SSH keypair (`bmc` only)**: Generate a dedicated Ed25519 keypair on `de-fsn1-remote` (`/home/{{ container_user }}/.config/termix/remote_access_ed25519`, `mode: 0600`) separate from automation/CI keys, mount the directory read-only at `/config:ro,z` (outside `/app/data`, least-privilege `0700` on host), and reference it as a file via `key: { file: /config/remote_access_ed25519 }`.
- **Centralized fleet SSH key distribution in `base.yml`**: Do **not** push SSH keys from `remote.yml`. Instead, `ansible/playbooks/base.yml` (`tags: [ssh-keys]`) reads `remote_access_ed25519.pub` from `de-fsn1-remote` and authorizes it **strictly for `bmc`** across all 22 managed hosts (`exclusive: false` until `ssh_public_key`, `ssh_automation_key`, and hypervisor admin keys are declared in Ansible so pruning never locks out access).
- **Verification assertions**: Add read-only `post_tasks` verifying key permissions, `hosts.yaml` schema/owner/strictness/host count, `username: bmc` on every host, `host.containers.internal` on `de-fsn1-remote`, and zero inline secret material.
- **Roadmap tracking (out of scope for this change)**:
  - Track **Migrate Termix database to PostgreSQL** (no dependencies).
  - Track **Distribute Termix on `co-axm1`** (blocked on a POSIX shared-directory mechanism or native Termix multi-node sync for `/app/data` encryption keys and plugins).

## Capabilities

### New Capabilities
- `termix-dynamic-hosts`: Declarative, zero-drift Termix host list generated from Ansible inventory using the Hosts Config plugin and a dedicated tool-agnostic remote-access SSH keypair.

## Impact

- **Playbooks**: `ansible/playbooks/remote.yml` (keypair generation, `hosts.yaml` template, least-privilege `/config:ro,z` mount, `TERMIX_HOSTS_CONFIG` env var, and verification assertions); `ansible/playbooks/base.yml` (centralized `ssh-keys` authorization of `remote_access_ed25519.pub` for `bmc` across all 22 hosts).
- **Templates**: `ansible/playbooks/templates/termix/hosts.yaml.j2`.
- **Docs**: `openspec/ROADMAP.md` (adds Termix PostgreSQL migration and `co-axm1` distribution entries).
- **No network/port/firewall/README topology changes**: Host count, subnets, peerings, Caddy routes, and DNS remain unchanged.
