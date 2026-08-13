# Libre Stack — Self-Hosted Private AI Assistant

**Date:** 2026-06-27
**Status:** Approved design
**Scope:** Single docker-compose stack with LibreChat, Firecrawl, SearXNG, Camofox, and supporting services on a single big box, fronted by an existing Zoraxy reverse proxy.

## 1. Purpose

A self-hosted, private AI assistant for a small group, exposed via a public domain through the user's existing Zoraxy reverse proxy. The assistant can:

- Answer questions grounded in current web results (SearXNG)
- Extract clean text from arbitrary URLs (Firecrawl MCP)
- Drive a stealth browser when a page needs login, click, or JS-only flow (Camofox MCP)
- Accept file uploads with OCR and use them as context via RAG
- Remember per-user preferences across sessions

## 2. Architecture

### 2.1 Services

Thirteen containers, all in one `compose.yaml`, all on a single bridge network `libre-stack`.

| # | Service | Role | Image | Host port |
|---|---|---|---|---|
| 1 | `librechat` | Chat UI / API | `librechat/librechat:v0.7.x` (pinned) | **3080** |
| 2 | `mongo` | LibreChat DB (users, messages, memory) | `mongo:7` | — |
| 3 | `meilisearch` | RAG index | `getmeili/meilisearch:v1.10` | — |
| 4 | `tesseract` | OCR sidecar | `librechat/tesseract:latest` | — |
| 5 | `firecrawl-api` | REST scrape/crawl | `firecrawl/firecrawl:latest` | **3002** |
| 6 | `firecrawl-worker` | bullmq worker | `firecrawl/firecrawl:latest` | — |
| 7 | `firecrawl-playwright` | Headless browser | `firecrawl/firecrawl-playwright:latest` | — |
| 8 | `firecrawl-redis` | BullMQ queue | `redis:7-alpine` | — |
| 9 | `firecrawl-postgres` | Firecrawl metadata | `postgres:16-alpine` | — |
| 10 | `searxng` | Metasearch | `searxng/searxng:latest` | **8080** |
| 11 | `mcp-firecrawl` | MCP server for Firecrawl | `ghcr.io/mendableai/firecrawl-mcp-server:latest` | — |
| 12 | `mcp-camofox` | MCP server for Camofox browser | `ghcr.io/redf0x1/camofox-mcp:latest` | — |
| 13 | `camofox-browser` | Go stealth Firefox backend | `ghcr.io/redf0x1/camofox-browser:latest` | — |

Three host ports (`3080`, `3002`, `8080`) — Zoraxy terminates TLS and forwards per-subdomain. All other services are internal-only on the bridge network.

### 2.4 Volumes

Named volumes declared at the bottom of `compose.yaml`:

| Volume | Owner | Purpose |
|---|---|---|
| `mongo-data` | `mongo` | LibreChat DB |
| `meili-data` | `meilisearch` | RAG index |
| `firecrawl-postgres-data` | `firecrawl-postgres` | Firecrawl metadata |
| `firecrawl-redis-data` | `firecrawl-redis` | BullMQ queues (transient) |
| `firecrawl-playwright-data` | `firecrawl-playwright` | browser cache |
| `camofox-data` | `camofox-browser` | browser profile, cookies |
| `librechat-uploads` | `librechat` | user-uploaded files (RAG source) |

No volume for SearXNG — its only stateful bits are the in-process limiter and the redis-backed secret key, neither needs persistence in our config.

### 2.2 Data flow

```
User → Zoraxy (TLS) → librechat:3080
                         │
                         ├─→ mongo:27017          (users, messages, memory)
                         ├─→ meilisearch:7700     (RAG index)
                         ├─→ tesseract:5000       (OCR)
                         ├─→ searxng:8080         (web_search plugin → JSON)
                         ├─→ mcp-firecrawl:3000   (scrape/crawl tools)
                         ├─→ mcp-camofox:8000     (browser tools)
                         │       └─→ camofox-browser:8080
                         └─→ 192.168.31.246:13305 (Lemonade LLM, via host LAN)

User → Zoraxy → firecrawl-api:3002 (only via mcp-firecrawl from librechat;
                  also direct from Zoraxy as escape hatch for debugging)
```

LibreChat is the only service that talks to Lemonade (the LLM). Firecrawl and Camofox are tools called by LibreChat's agents, not by users directly.

### 2.3 MCP tool surface

LibreChat's default agent inherits all globally registered MCP servers plus the built-in `web_search` tool.

- `web_search` → hits SearXNG JSON endpoint.
- `firecrawl_scrape`, `firecrawl_crawl`, `firecrawl_map`, `firecrawl_extract` → mcp-firecrawl.
- `camofox_navigate`, `camofox_click`, `camofox_fill`, `camofox_screenshot`, `camofox_extract_text` → mcp-camofox.

## 3. `librechat.yaml`

Mounted at `/app/librechat.yaml` in the `librechat` container. Interpolation from `.env` via `${VAR}`.

```yaml
version: 1.2.1
cache: true

# Auth: admin-provisioned only, no public signup
registration:
  closed: true

# Endpoint: custom OpenAI-compatible Lemonade on host LAN
endpoints:
  custom:
    - name: "Lemonade"
      apiKey: "${LEMONADE_API_KEY}"
      baseURL: "${LEMONADE_BASE_URL}"
      models:
        default: ["${LEMONADE_DEFAULT_MODEL}"]
        fetch: true

# Web search via SearXNG JSON endpoint
webSearch:
  searxng:
    baseURL: "http://searxng:8080"

# MCP servers (HTTP/SSE)
mcpServers:
  firecrawl:
    type: "http"
    url: "http://mcp-firecrawl:3000"
    timeout: 60000
  camofox:
    type: "http"
    url: "http://mcp-camofox:8000"
    timeout: 120000

# File uploads + RAG + OCR
fileConfig:
  endpoints:
    default:
      fileSizeLimitMB: 100
      serverFileSizeLimitMB: 100
  ocr:
    apiBaseUrl: "http://tesseract:5000"
    apiKey: "${TESSERACT_API_KEY}"

# Cross-session memory (per user, persisted in mongo)
memory:
  disabled: false

# Interface
interface:
  customWelcome: "Private research assistant — search, scrape, browse."
  modelSelect: true
  agents: true
```

### 3.1 Notes

- `models.fetch: true` calls `GET ${baseURL}/models` at startup so the chat UI updates when Lemonade swaps models. `LEMONADE_DEFAULT_MODEL` in `.env` provides a fallback when the endpoint is unreachable.
- `registration.closed: true` plus `ADMIN_EMAIL`/`ADMIN_USERNAME`/`ADMIN_PASSWORD` env vars gives one initial admin on first boot.
- LibreChat creates a default agent automatically; the global `mcpServers` and `webSearch` sections attach tools to it without per-agent config.

## 4. SearXNG config

Mounted at `/etc/searxng/settings.yml` (read-only). SearXNG is the security-sensitive service — left open it becomes an open proxy.

```yaml
use_default_settings: true

server:
  bind_address: "0.0.0.0"
  port: 8080
  secret_key: "${SEARXNG_SECRET}"
  default_theme: simple

search:
  formats: [json]

ui:
  default_theme: simple

limiter:
  enable: true
  per_ip:
    window: 60
    burst: 30
```

- `formats: [json]` — JSON only, no public HTML UI.
- Zoraxy is configured to forward only authenticated upstream requests to `host:8080` (escape-hatch path documented in README, not built into the stack).
- `limiter` caps per-IP abuse even if the shared-secret header leaks.

## 5. `.env` layout

One file at the repo root. Never committed (`.gitignore`). Generated by `bin/bootstrap.sh` on first run.

```dotenv
# Domain / Zoraxy
DOMAIN=chat.example.com
LIBRECHAT_INT_URL=http://librechat:3080

# Lemonade (custom LLM endpoint)
LEMONADE_API_KEY=lemonade
LEMONADE_BASE_URL=http://192.168.31.246:13305/v1
LEMONADE_DEFAULT_MODEL=llama-3.1-8b

# LibreChat core
CREDS_KEY=<openssl rand -hex 32>
CREDS_IV=<openssl rand -hex 16>
JWT_SECRET=<openssl rand -hex 32>
JWT_REFRESH_SECRET=<openssl rand -hex 32>
ADMIN_EMAIL=you@example.com
ADMIN_USERNAME=admin
ADMIN_PASSWORD=<long random; change at first login>

# Mongo / Meili
MONGO_URI=mongodb://mongo:27017/librechat
MEILI_NO_ANALYTICS=true
MEILI_MASTER_KEY=<openssl rand -hex 32>

# OCR / Tesseract
TESSERACT_API_KEY=<openssl rand -hex 16>

# Firecrawl
FIRECRAWL_API_KEY=<openssl rand -hex 32>
USE_DB_AUTHENTICATION=false

# SearXNG
SEARXNG_SECRET=<openssl rand -hex 32>

# Camofox
CAMOFOX_API_KEY=<openssl rand -hex 16>
```

## 6. MCP + Camofox wiring

### 6.1 `mcp-firecrawl`

```yaml
mcp-firecrawl:
  image: ghcr.io/mendableai/firecrawl-mcp-server:latest
  command: ["node", "dist/index.js", "--http", "--port", "3000"]
  environment:
    - FIRECRAWL_API_URL=http://firecrawl-api:3002
    - FIRECRAWL_API_KEY=${FIRECRAWL_API_KEY}
  depends_on:
    - firecrawl-api
  networks: [libre-stack]
  restart: unless-stopped
```

### 6.2 `mcp-camofox` + `camofox-browser`

```yaml
camofox-browser:
  image: ghcr.io/redf0x1/camofox-browser:latest
  networks: [libre-stack]
  restart: unless-stopped
  volumes:
    - camofox-data:/data

mcp-camofox:
  image: ghcr.io/redf0x1/camofox-mcp:latest
  command: ["python", "-m", "camofox_mcp", "--http", "--port", "8000"]
  environment:
    - CAMOFOX_BROWSER_URL=http://camofox-browser:8080
    - CAMOFOX_API_KEY=${CAMOFOX_API_KEY}
  depends_on:
    - camofox-browser
  networks: [libre-stack]
  restart: unless-stopped
```

Both MCP servers are internal-only — no host port published. LibreChat reaches them by service name on `libre-stack`.

## 7. Operations

### 7.1 Bootstrap (`bin/bootstrap.sh`)

- If `.env` missing: copy `.env.example`, fill `openssl rand -hex N` placeholders, print generated values.
- Verify `192.168.31.246:13305/v1/models` reachable from host.
- `docker compose pull && docker compose up -d`.
- Wait for `librechat` healthcheck. Print URL + admin creds.
- Idempotent.

### 7.2 Backups (`bin/backup.sh`)

| Volume | Contents | Method |
|---|---|---|
| `mongo-data` | users, messages, memory | `mongodump` |
| `meili-data` | RAG index | Meili snapshot API |
| `firecrawl-postgres-data` | Firecrawl metadata | `pg_dump` |
| `camofox-data` | browser profile | `tar` |
| `librechat-uploads` | user files | `tar` |
| `firecrawl-redis-data` | BullMQ queues | skip — reconstructible |
| `firecrawl-playwright-data` | browser cache | skip |

Output to `${BACKUP_DIR}/YYYY-MM-DD/`, retain 14 days. Intended for host cron, not in the stack.

### 7.3 Updates (`bin/update.sh`)

- `docker compose pull`
- `docker compose up -d`
- Healthcheck grace period: 2 minutes for LibreChat and Firecrawl. On failure, `docker compose down` and emit a clear error (rollback to previous tag is left as a manual decision; tags are pinned for LibreChat and `:latest` for Firecrawl/SearXNG).

### 7.4 Smoke tests (`bin/smoke.sh`)

- `curl /api/health` on librechat, firecrawl-api, searxng.
- LibreChat login as admin.
- SearXNG `GET /search?q=test&format=json` returns `results` array.
- Firecrawl `POST /v1/scrape` against `https://example.com` returns markdown.
- mcp-camofox `GET /tools` returns tool list.
- End-to-end (gated by `RUN_E2E=1`): LibreChat → Lemonade prompt round-trip with a known answer.

### 7.5 Monitoring

Not in scope for v1. `docker stats` + Zoraxy logs are sufficient. Prometheus / Grafana added when a real need surfaces.

## 8. Zoraxy config (documented, not built)

```
chat.example.com      → http://host:3080    (librechat)
search.example.com    → http://host:8080    (searxng, escape hatch)
scrape.example.com    → http://host:3002    (firecrawl-api, escape hatch)
```

SearXNG and Firecrawl host ports are exposed mainly for direct operator access during debugging; production traffic flows exclusively through `chat.example.com`.

## 9. Open questions / future

- Replace Lemonade with local Ollama: add `ollama` container, switch `endpoints.custom[0].baseURL` to `http://ollama:11434/v1`.
- Add OAuth (Google/GitHub) to LibreChat when group grows past ~5 users.
- Per-user MCP scoping if multi-tenant safety ever becomes a concern.
- Backup encryption at rest.