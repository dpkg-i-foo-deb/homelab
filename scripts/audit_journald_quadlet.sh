#!/usr/bin/env bash
# Read-only audit of systemd-journald, /var/log/journal tmpfs mount,
# and non-root `journalctl --user` access across all Incus containers on a hypervisor.
set -euo pipefail

for c in $(incus list -c n --format csv | sort); do
  echo "=== $c ==="
  incus exec "$c" -- sh -c '
    echo "-- journald config --"
    grep -vE "^(#|$)" /etc/systemd/journald.conf /etc/systemd/journald.conf.d/*.conf 2>/dev/null || true
    echo "-- journal dirs --"
    ls -ld /run/log/journal /run/log/journal/* /var/log/journal /var/log/journal/* 2>/dev/null || true
    echo "-- mounts --"
    findmnt -no TARGET,FSTYPE,OPTIONS /run /var/log/journal /var/log /tmp /var/tmp 2>/dev/null || true
    echo "-- bmc groups, podman logDriver, journalctl --user --"
    id bmc 2>/dev/null || true
    if command -v machinectl >/dev/null 2>&1; then
      machinectl shell bmc@ /bin/sh -c "podman info --format \"logDriver={{.Host.LogDriver}}\" 2>/dev/null; journalctl --user -n 2 --no-pager" 2>&1 | head -n 10 || true
    fi
  '
done
