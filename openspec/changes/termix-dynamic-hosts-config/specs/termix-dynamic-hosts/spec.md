## ADDED Requirements

### Requirement: Dynamic Inventory-Driven Termix Hosts Config
Termix on `de-fsn1-remote` SHALL load its SSH host list from a declarative `version: 1` YAML file generated directly from `ansible/inventory/production/hosts.yaml` and mounted read-only outside `/app/data` at `/config/hosts.yaml`.

#### Scenario: All managed hosts are rendered with site/group folders
- **WHEN** `ansible/playbooks/remote.yml` renders `/home/bmc/.config/termix/hosts.yaml`
- **THEN** the file contains `version: 1`, `strict: true`, `owner: "Mateo Estrada Ramírez"`, no `share:` rules, and one entry for every host in `groups['all']` (22 managed hosts, excluding unmanaged devices)
- **AND** each host is placed in a `<site> / <group>` folder derived from its Ansible site and primary functional group

#### Scenario: Termix self-connection uses Podman host gateway
- **WHEN** the entry for `de-fsn1-remote` is rendered
- **THEN** its `ip` is `host.containers.internal` and its `port` is `22`

### Requirement: Dedicated Tool-Agnostic Remote-Access SSH Key
Termix SHALL authenticate to managed hosts using a dedicated Ed25519 keypair (`remote_access_ed25519`) separate from automation/CI keys, without committing private key material to the repository or embedding it inside `hosts.yaml`.

#### Scenario: Least-privilege key generation and mount
- **WHEN** `ansible/playbooks/remote.yml` runs on `de-fsn1-remote`
- **THEN** `/home/bmc/.config/termix` has mode `0700` owned by `bmc:bmc` and is mounted read-only to `/config:ro,z`
- **AND** `/home/bmc/.config/termix/remote_access_ed25519` has mode `0600` owned by `bmc:bmc`
- **AND** every host entry in `hosts.yaml` specifies `authType: key` and `key: { file: /config/remote_access_ed25519 }`

#### Scenario: Public key authorized fleet-wide via base.yml (bmc only)
- **WHEN** `ansible/playbooks/base.yml` (`tags: [ssh-keys]`) executes across `hosts: all`
- **THEN** the generated `remote_access_ed25519.pub` key is present in `authorized_keys` **only for `bmc`** on all 22 managed hosts (never `ansible` or `root`)
- **AND** `ansible/playbooks/remote.yml` does not push SSH keys to other hosts
- **AND** existing authorized keys are preserved (`exclusive: false`) until OpenTofu/hypervisor keys are declared in Ansible
