# Proposal: Fix Podman Image-Pull Temporary Storage (`image_copy_tmp_dir = "storage"`)

## Why (Incident)

During `datastore.yml` rollout on `de-fsn1-db-01`, pulling `registry.baremetalcloud.org/dockerhub/library/postgres:19` failed with:

```text
Error: copying system image from manifest list: writing blob:
storing blob to file "/var/tmp/container_images_storage.../6": no space left on device
```

Auditing **all 21 system containers** showed that every `vps-hetzner` container except `de-fsn1-db-01` has `/var/tmp` capped at **`32MiB` `tmpfs:`** (and `co-axm1` containers at **`128MiB` `tmpfs:`**). Because Podman defaults `image_copy_tmp_dir` to `/var/tmp`, any large image pull or `podman-auto-update` run (Postgres, Keycloak, Immich, Zot, Termix, TriliumNext) can hit `ENOSPC`. Simply inflating `/var/tmp` `tmpfs:` to `512MiB+` across every container wastes scarce RAM on Hetzner (`7.6 GiB` total, `0B` swap).

*(Active change `ha-distributed-datastore` is paused until this incident fix is resolved.)*

## What Changes

- **Configure Podman natively to stage image pulls on disk (`image_copy_tmp_dir = "storage"`)** via an XDG-compliant drop-in managed by `roles/podman`:
  - Path: `/home/{{ container_user }}/.config/containers/containers.conf.d/10-homelab.conf`
  - Setting: `[engine]\nimage_copy_tmp_dir = "storage"`
  - Keeps `graphRoot` at its standard rootless path (`~/.local/share/containers/storage`) — **no `graphRoot` migration required**.
  - Keeps `/var/tmp` and `/tmp` `tmpfs:` small and predictable (saving RAM on `de-fsn1`) and avoids setting global `$TMPDIR` (so normal ephemeral tools stay on `tmpfs:`).
- **Add read-only verification in `roles/podman/tasks/verify.yml`** asserting both the drop-in file and that `podman info` reports `ImageCopyTmpDir` inside `graphRoot` (not `/var/tmp` or `/tmp`).
- **Right-size 6 tight `/home` volumes** so every container fits its images, named volumes, running containers, and ~2× largest image for `image_copy_tmp_dir = "storage"` staging:
  - `de-fsn1` (`btrfs`, thin-provisioned): `vpn-data` `1GiB → 3GiB`, `dns-hetzner-data` `1GiB → 2GiB`, `de-fsn1-db-01-home` `2GiB → 4GiB`, `de-fsn1-mon-data` `2GiB → 4GiB`, `security_data` `5GiB → 8GiB`.
  - `co-axm1` (thick `lvm`): `co-axm1-db-01-home` `4GiB → 8GiB`.
- **Revert reactive `512MiB` `/var/tmp` bumps** on `de-fsn1-db-01` and `co-axm1-db-01` back to clean small `tmpfs:` caps (`32–64MiB` / `128MiB`) after `image_copy_tmp_dir = "storage"` is verified live.

## Capabilities

### New Capabilities
- `podman-pull-storage`: Fleet-wide Podman configuration keeping image-pull blob staging out of RAM-bound `/var/tmp` `tmpfs:` and inside `<graphRoot>/tmp`, verified by `roles/podman/tasks/verify.yml`.

## Impact

- **Role touched:** `roles/podman` (drop-in template + task + `tasks/verify.yml` assertions).
- **Containers affected:** All Podman-enabled system containers on both `co-axm1` and `de-fsn1` (rolling out `de-fsn1-db-01` as canary first).
- **No `graphRoot` migration, no global `$TMPDIR` override, no container downtime** (config drop-in applies immediately to the next `podman` / `podman-auto-update` call).
