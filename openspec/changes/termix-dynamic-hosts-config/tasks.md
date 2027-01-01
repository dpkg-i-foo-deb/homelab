## 1. Planning & Roadmap

- [x] 1.1 Document Termix HA research findings (PostgreSQL multi-instance support + `/app/data` encryption key caveat)
- [x] 1.2 Add **Migrate Termix database to PostgreSQL** (no dependencies) and **Distribute Termix on `co-axm1`** (depends on POSIX shared directory / native Termix support) to `openspec/ROADMAP.md`

## 2. Implementation

- [x] 2.1 Create `ansible/playbooks/templates/termix/hosts.yaml.j2` rendering all 22 managed hosts from Ansible inventory with `<site> / <group>` folders, `strict: true`, `owner: "Mateo Estrada Ramírez"`, `port: 22`, `host.containers.internal` for `de-fsn1-remote`, and `{ file: /config/remote_access_ed25519 }`
- [x] 2.2 Update `ansible/playbooks/remote.yml` to generate `remote_access_ed25519` idempotently (`0600`), mount `/home/{{ container_user }}/.config/termix:/config:ro,z` with `0700` host perms (`recurse: false`), and set `TERMIX_HOSTS_CONFIG: /config/hosts.yaml`
- [x] 2.3 Update `ansible/playbooks/base.yml` (`tags: [ssh-keys]`) to read `remote_access_ed25519.pub` from `de-fsn1-remote` and authorize it strictly for `bmc` across all 22 managed hosts (`exclusive: false` until remaining keys are declared in Ansible)
- [x] 2.4 Add read-only `post_tasks:` verification assertions covering directory/key permissions, `hosts.yaml` YAML validity, owner/strict mode, `username: bmc`, host count parity with `groups['all']`, and `host.containers.internal` for `de-fsn1-remote`

## 3. Validation & Rollout

- [x] 3.1 Run `python3 scripts/check_yaml_format.py` on `remote.yml` and `base.yml`
- [ ] 3.2 Operator runs `ansible-playbook ansible/playbooks/remote.yml` then `ansible-playbook ansible/playbooks/base.yml --tags ssh-keys` from bastion and verifies all 22 hosts load in Termix UI under `<site> / <group>` folders and SSH connects cleanly (including `de-fsn1-remote` via `host.containers.internal`)
