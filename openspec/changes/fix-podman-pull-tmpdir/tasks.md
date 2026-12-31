# Tasks: Fix Podman Image-Pull Temporary Storage

## 0. Pre-Flight Read-Only Audit

- [ ] 0.1 Confirm live `df -h /home /var/tmp` on small `de-fsn1` containers (`vpn`, `de-fsn1-mon`, `de-fsn1-db-01`, `dns-hetzner`) and `co-axm1-media` (Immich).

## 1. Role Implementation (`roles/podman`)

- [x] 1.1 Create `roles/podman/templates/10-homelab.conf.j2` (`[engine]\nimage_copy_tmp_dir = "storage"`).
- [x] 1.2 Add task file `roles/podman/tasks/containers_conf.yml` (imported from `tasks/main.yml`) creating `~/.config/containers/containers.conf.d/10-homelab.conf` (owner `container_user`, mode `0644`, XDG-compliant).
- [x] 1.3 Add read-only assertions to `roles/podman/tasks/verify.yml`: drop-in exists and `podman info`'s `Store.ImageCopyTmpDir` starts with `Store.GraphRoot` (not `/var/tmp` or `/tmp`).

## 2. Canary & Fleet Rollout

- [x] 2.1 Canary on `de-fsn1-db-01`: run `base.yml --limit de-fsn1-db-01 --ask-vault-pass --ask-become-pass`, confirm `verify.yml` passes, then run `datastore.yml --limit de-fsn1-db-01` and verify `postgres:19` pulls with `/var/tmp` usage near `0%`. *(Verified live: `/var/tmp` `32M`, `0` used, `0%`.)*
- [ ] 2.2 Resize the 6 tight `/home` volumes in OpenTofu (`vpn-data` `1→3GiB`, `dns-hetzner-data` `1→2GiB`, `de-fsn1-db-01-home` `2→4GiB`, `de-fsn1-mon-data` `2→4GiB`, `security_data` `5→8GiB`, `co-axm1-db-01-home` `4→8GiB`). *(OpenTofu updated; run `tofu apply` on `bastion` if not yet applied.)*
- [x] 2.3 Roll out `base.yml` across remaining containers on `de-fsn1` and `co-axm1` (never full `site.yml`). *(Passed across `all:!hypervisors` with `any_errors_fatal = True` and DNS drift check.)*
- [ ] 2.4 Revert the reactive `512MiB` `/var/tmp` `tmpfs:` bumps on `de-fsn1-db-01` (`→ 32MiB`) and `co-axm1-db-01` (`→ 128MiB`) once verified. *(Reverted in OpenTofu; apply on `bastion`.)*

## 3. Archive & Resume

- [ ] 3.1 Sync `openspec/specs/podman-pull-storage/spec.md`, archive `fix-podman-pull-tmpdir`, and resume `ha-distributed-datastore`.
