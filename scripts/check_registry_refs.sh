#!/usr/bin/env bash
set -euo pipefail

# Audit repository for non-canonical registry port suffixes (:5000 / :443).
# Excludes Caddy's backend proxy target (10.0.0.14:5000) and optional
# --allow-caddy-5000 transition flag during cutover.

ALLOW_CADDY_5000=0
if [[ "${1:-}" == "--allow-caddy-5000" ]]; then
  ALLOW_CADDY_5000=1
fi

PATTERN='(\{\{ registry_host \}\}\.\{\{ internet_host \}\}|registry\.baremetalcloud\.org):(5000|443)'
HITS="$(grep -rnE "$PATTERN" ansible/ .woodpecker/ infra/ 2>/dev/null || true)"

if [[ "$ALLOW_CADDY_5000" -eq 1 && -n "$HITS" ]]; then
  HITS="$(printf '%s\n' "$HITS" | grep -v 'templates/caddy/sites/home-server/zot\.caddy\.j2:' || true)"
fi

if [[ -n "$HITS" ]]; then
  echo "FAIL: Found non-canonical registry port references:" >&2
  printf '%s\n' "$HITS" >&2
  exit 1
fi

echo "OK: All registry callers use canonical registry.baremetalcloud.org"
