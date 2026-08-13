#!/usr/bin/env bash
# bin/smoke.sh — post-up sanity checks.
# Exits non-zero on first failure.

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

# shellcheck disable=SC1091
. "$REPO_ROOT/.env"

fail=0
log() { printf '[%s] %s\n' "$(date -u +%H:%M:%S)" "$*"; }
check() {
  local name="$1"; shift
  if "$@"; then
    log "  ✓ $name"
  else
    log "  ✗ $name"
    fail=1
  fi
}

log "Smoke checks"

check "librechat /api/health" \
  bash -c 'curl -fsS http://localhost:3080/api/health >/dev/null'

check "admin-panel responds" \
  bash -c 'curl -fsS -o /dev/null http://localhost:3090/'

check "firecrawl-api v1/scrape health" \
  bash -c "curl -fsS -H 'Authorization: Bearer ${FIRECRAWL_API_KEY}' \
    http://localhost:3002/v1/scrape -X POST \
    -H 'Content-Type: application/json' \
    -d '{\"url\":\"https://example.com\"}' | grep -q '\"markdown\"'"

check "searxng JSON search" \
  bash -c 'curl -fsS "http://localhost:8080/search?q=test&format=json" \
    | grep -q "\"results\""'

check "camofox-browser health" \
  bash -c 'docker compose exec -T camofox-browser wget -qO- http://localhost:9377/health 2>/dev/null | grep -q .'

check "mongo responds" \
  bash -c 'docker compose exec -T mongo mongosh --quiet --eval "db.runCommand({ping:1}).ok" | grep -q 1'

check "firecrawl-postgres responds" \
  bash -c "docker compose exec -T firecrawl-postgres pg_isready -U postgres | grep -q 'accepting connections'"

if [[ "${RUN_E2E:-0}" == "1" ]]; then
  log "E2E enabled — LibreChat → Lemonade round-trip"
  check "lemonade reachable" \
    bash -c "curl -fsS --max-time 5 ${LEMONADE_BASE_URL}/models >/dev/null"
fi

if (( fail )); then
  log "FAILED — see ✗ lines above"
  exit 1
fi
log "ALL CHECKS PASSED"