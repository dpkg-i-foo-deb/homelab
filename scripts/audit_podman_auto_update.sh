#!/usr/bin/env bash
# Read-only fleet audit of Podman Quadlet auto-update readiness & state.
# Run on an Incus hypervisor (co-axm1-hv-01 or de-fsn1-hv-01).
# Usage: ./scripts/audit_podman_auto_update.sh [instance ...]
# Zero secrets are printed.

set -euo pipefail

USER_NAME="${CONTAINER_USER:-bmc}"

if [ "$#" -gt 0 ]; then
  INSTANCES=("$@")
else
  mapfile -t INSTANCES < <(incus list status=running type=container -c n --format csv | sort)
fi

if [ "${#INSTANCES[@]}" -eq 0 ]; then
  echo "No running Incus containers found." >&2
  exit 1
fi

for inst in "${INSTANCES[@]}"; do
  echo "================================================================"
  echo "INSTANCE: ${inst}"
  echo "================================================================"
  if ! incus exec "${inst}" -- id "${USER_NAME}" >/dev/null 2>&1; then
    echo "  (no '${USER_NAME}' user — skipping)"
    continue
  fi

  incus exec "${inst}" -- machinectl shell "${USER_NAME}@" /bin/sh -c '
    echo "--- timer ---"
    printf "enabled=%s active=%s\n" \
      "$(systemctl --user is-enabled podman-auto-update.timer 2>/dev/null || echo unknown)" \
      "$(systemctl --user is-active podman-auto-update.timer 2>/dev/null || echo unknown)"
    systemctl --user list-timers podman-auto-update.timer --all --no-pager 2>/dev/null || true

    echo "--- last podman-auto-update.service run ---"
    systemctl --user show podman-auto-update.service -p ActiveState,SubState,Result,ExecMainExitTimestamp --no-pager 2>/dev/null || true
    journalctl --user -u podman-auto-update.service -n 5 --no-pager 2>/dev/null || true

    echo "--- quadlet files ---"
    qdir="${HOME}/.config/containers/systemd"
    if [ -d "${qdir}" ]; then
      for f in "${qdir}"/*.container; do
        [ -f "${f}" ] || continue
        img=$(grep -m1 "^Image=" "${f}" || echo "Image=<missing>")
        au=$(grep -m1 "^AutoUpdate=" "${f}" || echo "AutoUpdate=<missing>")
        printf "  %s | %s | %s\n" "$(basename "${f}")" "${img}" "${au}"
      done
    else
      echo "  (no ${qdir})"
    fi

    echo "--- running containers ---"
    podman ps --format "  {{.Names}} | {{.Image}} | {{.CreatedAt}} | {{.Status}}" 2>/dev/null || true

    echo "--- podman auto-update --dry-run ---"
    podman auto-update --dry-run 2>&1 || echo "  (dry-run exited $?)"
  '
done
