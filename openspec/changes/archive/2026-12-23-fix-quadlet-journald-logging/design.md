# Design: Root-Cause Analysis & RAM-Only Fix for Quadlet / `systemd-journald` Logging

## Confirmed Root Cause

1. **Upstream `systemd` limitation (`systemd/systemd#2744`):**
   - `SplitMode=uid` (which creates per-UID `user-1000.journal` files with ACLs so `journalctl --user` works for non-root users) **is NOT implemented for `Storage=volatile`** (`/run/log/journal`).
   - Even when `bmc` is a member of `systemd-journal`, `journalctl --user -u <unit>` fails with `No journal files were found.` whenever `systemd-journald` runs purely in volatile mode without a flushed `user-1000.journal`.
2. **Existing cloud-init mismatch (`cube-server` & `vps-hetzner`):**
   - Both `cloud-init/generic.yml.tftpl` files write:
     ```ini
     [Journal]
     Storage=volatile
     SystemMaxUse=100M
     ```
   - `SystemMaxUse=` is completely ignored under `Storage=volatile` (volatile storage only reads `RuntimeMaxUse=`).
3. **Why zero NVMe writes still matters:**
   - `co-axm1-hv-01` uses an inexpensive NVMe with low write endurance, so keeping container journal logs **strictly in RAM** is a hard requirement.
4. **No role ownership / drift control:**
   - No Ansible role manages `/etc/systemd/journald.conf.d/`.
   - `systemd-journal` group membership sits loosely in `ansible/playbooks/base.yml` instead of `roles/base/`.
   - `roles/quadlet_service/tasks/quadlet.yml` omits explicit `log_driver: journald`.

## Native Zero-Workaround Solution: `/var/log/journal` on `tmpfs:` + `Storage=persistent`

Instead of fighting `systemd-journald`'s `Storage=volatile` limitations or forcing `root` / awkward `journalctl` flags:

1. **Mount `/var/log/journal` on `tmpfs:` in OpenTofu** (matching `/tmp` and `/var/tmp` already used on every container):
   ```hcl
   device {
     name = "journal"
     type = "disk"
     properties = {
       path   = "/var/log/journal"
       source = "tmpfs:"
     }
   }
   ```
   - **Zero NVMe writes** — 100% RAM-backed!
   - **Important note on `tmpfs` sizing:** Without a size cap, Incus `tmpfs:` defaults to 50% of container RAM — `SystemMaxUse=100M` in `journald` caps journal usage strictly to **100 MB** inside that `tmpfs`. (On `512MiB` containers like `dns-hetzner`, consider `SystemMaxUse=50M` or `100M` based on audit headroom.)

2. **Configure `systemd-journald` declaratively in `roles/base/`** (`/etc/systemd/journald.conf.d/10-homelab.conf`, and mirrored in both sites' `cloud-init/generic.yml.tftpl`):
   ```ini
   [Journal]
   Storage=persistent
   SplitMode=uid
   SystemMaxUse=100M
   ```
   - Because `/var/log/journal` is a real directory backed by `tmpfs:`, `systemd-journald` takes its full `Storage=persistent` codepath:
     - Natively splits out `/var/log/journal/<machine-id>/user-1000.journal` with Debian's standard ACLs!
     - Natively enforces `SystemMaxUse=100M`!
     - Runs `systemd-tmpfiles --create --prefix /var/log/journal` so permissions (`root:systemd-journal` `2755` + default ACLs) are recreated cleanly on every boot!
     - **`journalctl --user -u <service>` works natively as `bmc`** on every single container with zero overrides!

3. **Explicitly configure `log_driver: journald` in `roles/quadlet_service/tasks/quadlet.yml`:**
   - Guarantees every Podman Quadlet container sends stdout/stderr to `journald`.

4. **Move `systemd-journal` group membership into `roles/base/`** (removed from `ansible/playbooks/base.yml`) and add read-only `tags: [verify]` assertions in `roles/base/tasks/verify.yml`:
   - `/var/log/journal` is mounted as `tmpfs` (confirming zero NVMe writes!).
   - Effective `journald` config sets `Storage=persistent`, `SplitMode=uid`, `SystemMaxUse=`.
   - `container_user` is in `systemd-journal` and `journalctl --user -n 1` works without `root`/`sudo`.

## Rollout Procedure (Stop Required for `tmpfs:` Device)

Incus **rejects hot-plugging `tmpfs:` disk devices on running containers**:
> `Failed to add device "journal": Device cannot be added when instance is running`

Therefore, do **NOT** run an untargeted `tofu apply` across live containers. Roll out **one container (or small safe group) at a time**:

1. **Stop** the target instance (`incus stop <instance-name>` on its hypervisor).
2. **Apply OpenTofu** scoped to that instance (`tofu apply -target=...`). *(The `lxc/incus` provider automatically restarts the instance after applying changes.)*
3. **Run `base.yml --limit <inventory-host>`** (deploys `10-homelab.conf`, flushes handlers to restart `systemd-journald`, and verifies `findmnt` = `tmpfs` + `journalctl --user -n 1` works as `bmc`).
4. **Confirm** `journalctl --user -u <service>` works as `bmc` before moving to the next container.

### Safe Rollout Order
- **Wave 1 (Canary — low risk):** `de-fsn1-reg` (`registry` on `hetzner-vps`; `co-axm1-reg` covers Zot via active-active Caddy failover).
- **Wave 2 (Secondary `de-fsn1`):** `dns-hetzner` (`de-fsn1-dns-lab`), `monitoring` (`de-fsn1-mon`), `knowledge` (`de-fsn1-km`), `vpn` (`de-fsn1-vpn`).
- **Wave 3 (`de-fsn1` critical):** `security` (`de-fsn1-sec`), `remote` (`de-fsn1-remote`), `reverse-proxy` (`de-fsn1-proxy`) — one at a time.
- **Wave 4 (`co-axm1`):** `torrent`, `monitoring`, `automation`, `streaming`, `code`, `registry`, `dns-home`, `dns-vpn`, `dns-homelab`, `reverse-proxy`, `bastion` (always keep `bastion` last and run its stop/apply/start carefully!).

## Fleet-Wide Audit Command (Phase 0 — Confirm Current State)

Run on **each hypervisor** (`bmc@cube` and `bmc@hetzner-vps`) before rollout:

```bash
for c in $(incus list -c n --format csv | sort); do
  echo "=== $c ==="
  incus exec "$c" -- sh -c '
    echo "-- journald effective config --"
    grep -vE "^(#|$)" /etc/systemd/journald.conf /etc/systemd/journald.conf.d/*.conf 2>/dev/null || true
    echo "-- journal dirs --"
    ls -ld /run/log/journal /run/log/journal/* /var/log/journal /var/log/journal/* 2>/dev/null || true
    echo "-- mounts (run/journal/tmp) --"
    findmnt -no TARGET,FSTYPE,OPTIONS /run /var/log/journal /var/log /tmp /var/tmp 2>/dev/null || true
    echo "-- bmc groups & journalctl --user --"
    id bmc 2>/dev/null || true
    machinectl shell bmc@ /bin/sh -c "podman info --format \"logDriver={{.Host.LogDriver}}\"; journalctl --user -n 2 --no-pager" 2>&1 | head -n 10 || true
  '
done
```
