#!/usr/bin/env bash
# bin/bootstrap.sh — first-run setup for Libre Stack.
# - Copies .env.example → .env if missing, filling secrets with openssl rand.
# - Verifies Lemonade endpoint reachable.
# - Pulls and brings up the stack.
# - Waits for librechat healthcheck, prints admin URL.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

ENV_FILE=".env"
EXAMPLE=".env.example"

if [[ ! -f "$EXAMPLE" ]]; then
  echo "ERROR: $EXAMPLE not found" >&2
  exit 1
fi

if [[ ! -f "$ENV_FILE" ]]; then
  echo "→ Creating $ENV_FILE from template"
  cp "$EXAMPLE" "$ENV_FILE"
  chmod 600 "$ENV_FILE"
fi

# Fill any "replace-with-openssl-rand-hex-N" placeholders.
filled=0
while IFS= read -r line; do
  key="${line%%=*}"
  if grep -q "^${key}=" "$ENV_FILE" \
      && grep "^${key}=" "$ENV_FILE" | grep -q "replace-with-openssl-rand-hex-"; then
    case "$key" in
      CREDS_IV|TESSERACT_API_KEY|CAMOFOX_API_KEY)
        bytes=16 ;;
      *)
        bytes=32 ;;
    esac
    val="$(openssl rand -hex "$bytes")"
    # In-place replace
    sed -i.bak "s|^${key}=.*|${key}=${val}|" "$ENV_FILE"
    rm "${ENV_FILE}.bak"
    filled=$((filled + 1))
  fi
done < <(grep -E '^[A-Z_]+=' "$EXAMPLE")

echo "→ Generated $filled secrets"

# Pull Lemonade URL + verify reachability
# shellcheck disable=SC1091
. "$ENV_FILE"
if [[ -n "${LEMONADE_BASE_URL:-}" ]]; then
  models_url="${LEMONADE_BASE_URL%/v1}/v1/models"
  echo "→ Checking Lemonade: $models_url"
  if command -v curl >/dev/null && curl -fsS --max-time 5 "$models_url" >/dev/null; then
    echo "  reachable ✓"
  else
    echo "  WARNING: Lemonade not reachable from host. Check $LEMONADE_BASE_URL"
  fi
fi

echo "→ docker compose pull"
docker compose pull

echo "→ docker compose up -d"
docker compose up -d

echo "→ Waiting for librechat healthcheck (up to 120s)…"
deadline=$((SECONDS + 120))
until docker compose ps librechat 2>/dev/null | grep -q "(healthy)"; do
  if (( SECONDS >= deadline )); then
    echo "ERROR: librechat did not become healthy in 120s" >&2
    echo "Last 50 log lines:" >&2
    docker compose logs --tail=50 librechat >&2 || true
    exit 1
  fi
  sleep 5
done

echo
echo "============================================================"
echo " Libre Stack is up."
echo " Zoraxy should proxy ${DOMAIN} → http://host:3080"
echo " Admin login: ${ADMIN_EMAIL}  (password from .env: ADMIN_PASSWORD)"
echo "============================================================"
