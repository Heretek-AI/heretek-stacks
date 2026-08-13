#!/usr/bin/env bash
# bin/update.sh — pull images and recreate the libre-stack.
# Healthcheck grace: 2 min for librechat + firecrawl-api.
# On healthcheck failure: prints error and leaves stack as-is
# (manual rollback — earlier tag must be re-pinned in compose).

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

log() { printf '[%s] %s\n' "$(date -u +%H:%M:%S)" "$*"; }

log "docker compose pull"
docker compose pull

log "docker compose up -d"
docker compose up -d

wait_healthy() {
  local svc="$1" deadline=$((SECONDS + 120))
  until docker compose ps "$svc" 2>/dev/null | grep -q "(healthy)"; do
    if (( SECONDS >= deadline )); then
      echo "ERROR: $svc did not become healthy in 120s" >&2
      docker compose logs --tail=80 "$svc" >&2 || true
      return 1
    fi
    sleep 5
  done
}

for svc in librechat firecrawl-api; do
  log "Waiting for $svc"
  wait_healthy "$svc"
done

log "Update complete."