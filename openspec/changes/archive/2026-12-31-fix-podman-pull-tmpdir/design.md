# Design: Fix Podman Image-Pull Temporary Storage

## 1. Fleet-Wide Audit of Current `tmpfs:` & `/home` Volume Caps

### `vps-hetzner` (`de-fsn1` — **4 CPUs / 7.6 GiB usable RAM, `0B` swap**)
| Instance | `limits.memory` | `/tmp` `tmpfs:` | `/var/tmp` `tmpfs:` | `journal` `tmpfs:` | `/home` Volume (`virt-main`) |
|---|---|---|---|---|---|
| `de-fsn1-db-01` | `1GiB` | `128MiB` | **`512MiB`** *(reactive bump)* | `128MiB` | `2GiB` |
| `dns-hetzner` | `512MiB` | `64MiB` | **`32MiB`** *(at risk!)* | `128MiB` | *(check `dns.tofu`)* |
| `knowledge` | `512MiB` | `64MiB` | **`32MiB`** *(at risk!)* | `128MiB` | `10GiB` |
| `de-fsn1-mon` | `768MiB` | `64MiB` | **`32MiB`** *(at risk!)* | `128MiB` | `2GiB` |
| `registry` | `1024MiB` | `128MiB` | **`32MiB`** *(at risk!)* | `128MiB` | `10GiB` |
| `remote` | `1536MiB` | `64MiB` | **`32MiB`** *(at risk!)* | `128MiB` | `5GiB` |
| `reverse-proxy` | `768MiB` | `64MiB` | **`32MiB`** *(at risk!)* | `128MiB` | `20GiB` |
| `security` | `1536MiB` | `128MiB` | **`32MiB`** *(at risk!)* | `128MiB` | `5GiB` |
| `vpn` | `512MiB` | `64MiB` | **`32MiB`** *(at risk!)* | `128MiB` | **`1GiB`** *(tight!)* |

### `cube-server` (`co-axm1` — **12 CPUs / 94 GiB usable RAM, `0B` swap**)
All 12 containers use `/var/tmp = 128MiB` (except `co-axm1-db-01` bumped reactively to `512MiB`). Large images like **Immich** (`immich-server`, `immich-machine-learning`, `immich_postgres`), **Zot**, and **Woodpecker** can easily exceed `128MiB` during compressed/staged layer pulls.

## 2. Official Podman Research Findings

Source: **`containers.conf(5)`** (`containers/common/docs/containers.conf.5.md`) and **`podman` upstream issue `#20839`**:

1. **Exact native option:**
   In `[engine]` table of `$XDG_CONFIG_HOME/containers/containers.conf.d/*.conf` (`~/.config/containers/containers.conf.d/10-homelab.conf`):
   ```toml
   [engine]
   image_copy_tmp_dir = "storage"
   ```
   - Official documentation: defaults to `"/var/tmp"`. **When set to `"storage"`, Podman uses the `containers/storage` temp directory (`<graphRoot>/tmp`)** — on disk, on the **same filesystem** as `graphRoot` (`~/.local/share/containers/storage/tmp`).
   - Same-filesystem staging avoids cross-device copies and lets layers move atomically into `graphRoot`.
2. **Precedence:**
   `TMPDIR` environment variable **overrides** `image_copy_tmp_dir`. Therefore we must **NOT** set a global `TMPDIR` (keep normal ephemeral apps on `/tmp` / `/var/tmp` `tmpfs:`).
3. **Should we change `graphRoot`?**
   **No.** `graphRoot` already sits on persistent disk inside `/home/bmc/.local/share/containers/storage` (NOT on `tmpfs:`). Changing `graphRoot` would force unnecessary volume/image migration on every container with zero benefit over `image_copy_tmp_dir = "storage"`.
4. **Known upstream caveat (`containers/podman#20839`):**
   The compat REST API `podman system service` commit path ignores `TMPDIR` / `image_copy_tmp_dir` and still touches `/var/tmp`. Our homelab runs **native local Podman CLI + Quadlets + `podman-auto-update`**, which honor `image_copy_tmp_dir = "storage"`.
5. **Drop-in vs full `containers.conf`:**
   Use a **drop-in** (`~/.config/containers/containers.conf.d/10-homelab.conf`) so distro defaults and any future drop-ins stay intact (mirrors our `sshd_config.d/99-homelab.conf` and `journald.conf.d/10-homelab.conf` conventions).

## 3. Rollout & `/home` Headroom Check

1. Implement drop-in template + task in **`roles/podman`** (XDG-compliant, `0644`, owned by `{{ container_user }}`).
2. Add read-only assertions to **`roles/podman/tasks/verify.yml`**:
   - Stat `~/.config/containers/containers.conf.d/10-homelab.conf`.
   - Read `podman info --format '{{ "{{.Store.ImageCopyTmpDir}}" }}'` and `'{{ "{{.Store.GraphRoot}}" }}'` (read-only `command` justified: no native module inspects Podman store config).
   - Assert `ImageCopyTmpDir` starts with `GraphRoot` (and is neither `/var/tmp` nor `/tmp`).
3. **Canary test on `de-fsn1-db-01`** (with `/var/tmp` still empty): run `base.yml --limit de-fsn1-db-01` (or `podman` role), then run `datastore.yml --limit de-fsn1-db-01` and confirm `postgres:19` pulls cleanly while `df -h /var/tmp` stays near **`0%`**.
4. **Right-size 6 tight `/home` volumes** on `virt-main` so every container can hold images + named volumes + running containers + ~2× largest image staging headroom:
   - `de-fsn1` (`btrfs`, thin-provisioned): `vpn-data` `1GiB → 3GiB`, `dns-hetzner-data` `1GiB → 2GiB`, `de-fsn1-db-01-home` `2GiB → 4GiB`, `de-fsn1-mon-data` `2GiB → 4GiB`, `security_data` `5GiB → 8GiB`.
   - `co-axm1` (thick `lvm`): `co-axm1-db-01-home` `4GiB → 8GiB`.
   - *(Leave `dns_*`/`torrent` unset pool-default volumes on `co-axm1` as-is; confirm `df -h /home` live.)*
5. Roll out `roles/podman` across the fleet (targeted playbooks, never full `site.yml`).
6. Revert `de-fsn1-db-01` `/var/tmp` (`512MiB` → `32MiB`) and `co-axm1-db-01` `/var/tmp` (`512MiB` → `128MiB`) once verified.

## 4. Alternatives Rejected

- **Inflate `/var/tmp` `tmpfs:` to `512MiB–1GiB` everywhere:** Wastes scarce RAM on `de-fsn1` (`7.6 GiB` host, `0B` swap) and still breaks for future >1 GiB images (e.g., ML/Immich).
- **Set global `TMPDIR` in `/etc/environment`:** Pollutes persistent disk with every app's ephemeral temp files and defeats the `tmpfs:` NVMe-saving setup.
- **Move `graphRoot`:** Unnecessary churn — `graphRoot` is already on persistent disk; only the *staging directory* (`image_copy_tmp_dir`) was wrongly pointed at `tmpfs:`.
- **Remove `/var/tmp` `tmpfs:` entirely:** Loses RAM-backed temp protection for normal short-lived files; `image_copy_tmp_dir = "storage"` isolates only Podman image pulls to disk.
