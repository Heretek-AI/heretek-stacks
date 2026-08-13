#!/usr/bin/env bash
# bin/backup.sh — snapshot libre-stack stateful volumes + databases.
# Targets:
#   - mongo-data          → mongodump
#   - meili-data          → meilisearch snapshot API
#   - firecrawl-postgres  → pg_dump
#   - camofox-data        → tar
#   - librechat-uploads   → tar
# Skipped: firecrawl-redis-data (queues, reconstructible),
#          firecrawl-playwright-data (browser cache).

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

# shellcheck disable=SC1091
. "$REPO_ROOT/.env"

BACKUP_DIR="${BACKUP_DIR:-$REPO_ROOT/backups}"
RETENTION_DAYS="${RETENTION_DAYS:-14}"
DATE="$(date -u +%Y-%m-%d)"
DEST="$BACKUP_DIR/$DATE"

mkdir -p "$DEST"

log() { printf '[%s] %s\n' "$(date -u +%H:%M:%S)" "$*"; }

log "Backing up to $DEST"

# ── Mongo ──────────────────────────────────────────────────────
log "mongo: mongodump"
docker compose exec -T mongo \
  mongodump --archive --gzip > "$DEST/mongo.archive.gz"

# ── MeiliSearch ────────────────────────────────────────────────
log "meili: snapshot"
SNAPSHOT_ID="libre-stack-$(date +%s)"
curl -fsS -X POST "http://localhost:7700/snapshots" \
  -H "Authorization: Bearer ${MEILI_MASTER_KEY}" \
  -H "Content-Type: application/json" \
  -d "{\"name\":\"${SNAPSHOT_ID}\"}" >/dev/null
sleep 3
# Snapshot lives inside meili-data; we'll back up the volume tarball next.
echo "$SNAPSHOT_ID" > "$DEST/meili-snapshot-id"

# ── Firecrawl postgres ─────────────────────────────────────────
log "firecrawl-postgres: pg_dump"
docker compose exec -T firecrawl-postgres \
  pg_dump -U postgres -d firecrawl --no-owner | gzip > "$DEST/firecrawl-postgres.sql.gz"

# ── camofox-data volume ───────────────────────────────────────
log "camofox-data: tar"
docker run --rm \
  -v libre-stack_camofox-data:/src:ro \
  -v "$DEST":/dst \
  alpine:3.19 \
  tar czf /dst/camofox-data.tar.gz -C /src .

# ── librechat-uploads volume ──────────────────────────────────
log "librechat-uploads: tar"
docker run --rm \
  -v libre-stack_librechat-uploads:/src:ro \
  -v "$DEST":/dst \
  alpine:3.19 \
  tar czf /dst/librechat-uploads.tar.gz -C /src .

# ── meili-data volume (snapshot is inside) ────────────────────
log "meili-data: tar (contains snapshot above)"
docker run --rm \
  -v libre-stack_meili-data:/src:ro \
  -v "$DEST":/dst \
  alpine:3.19 \
  tar czf /dst/meili-data.tar.gz -C /src .

log "Retention: prune $BACKUP_DIR older than $RETENTION_DAYS days"
find "$BACKUP_DIR" -mindepth 1 -maxdepth 1 -type d -mtime "+${RETENTION_DAYS}" -exec rm -rf {} +

log "Done. $DEST contents:"
ls -lh "$DEST"