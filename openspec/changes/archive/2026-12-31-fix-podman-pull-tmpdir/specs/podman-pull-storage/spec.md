## ADDED Requirements

### Requirement: Podman stages image pulls on persistent storage, not `/var/tmp` `tmpfs:`
Every rootless Podman host/container managed by `roles/podman` SHALL configure `image_copy_tmp_dir = "storage"` in an XDG-compliant drop-in (`/home/{{ container_user }}/.config/containers/containers.conf.d/10-homelab.conf`) without altering `graphRoot` or setting a global `TMPDIR` override, so large image pulls and `podman-auto-update` runs never exhaust RAM-bound `/var/tmp` `tmpfs:`.

#### Scenario: `podman info` resolves `ImageCopyTmpDir` inside `GraphRoot`
- **WHEN** `roles/podman` converges and `roles/podman/tasks/verify.yml` runs
- **THEN** `~/.config/containers/containers.conf.d/10-homelab.conf` exists with `image_copy_tmp_dir = "storage"` and `podman info` reports `Store.ImageCopyTmpDir` inside `Store.GraphRoot` (not `/var/tmp` or `/tmp`)

#### Scenario: Large image pulls succeed without filling `/var/tmp` `tmpfs:`
- **WHEN** `de-fsn1-db-01` pulls `postgres:19` (or `co-axm1-media` pulls Immich images)
- **THEN** blob staging uses `<graphRoot>/tmp` on disk, `/var/tmp` `tmpfs:` usage remains near `0%`, and pulls succeed even with small `/var/tmp` caps (`32MiB`–`128MiB`)
