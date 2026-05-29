# CVE Project

In progress, please wait...

An effective tool for keeping track of CVEs with the opportunity to check user technologies for vulnerabilities.
The main goal of the project is to provide a platform for CVE management and analysis.

---

## Overview

The system is based on a microservices architecture:

```
  [ vulnctl ]                        ← user CLI (query, last N days)
      |
    gRPC / REST
      |
  [ cve-core ]                       ← CVE storage domain
      |
    gRPC
      ↑
[ cve-collector (private) ]          ← Ingestion domain (Temporal-based)
```

- **vulnctl** — user CLI for querying CVEs
- **cve-core** — stores and manages CVE records in PostgreSQL
- **cve-collector** (private) — collects and handles CVE data from official vulnerabilities sources, orchestrated by Temporal; includes admin CLI (`src.cli`) reachable via `docker compose exec`

---

## Repositories

- Infrastructure & orchestration (this one): https://github.com/dillsh/cve-project
- CLI client: https://github.com/dillsh/vulnctl
- Core service: https://github.com/dillsh/cve-core
- Collector service (private): https://github.com/dillsh/cve-collector
- gRPC API contracts: https://github.com/dillsh/cve-gRPC

---

## Prerequisites

- Docker & Docker Compose
- [Task](https://taskfile.dev) (optional, for shortcut commands)

---

## Getting Started

### 1. Clone all services into one directory

```bash
git clone https://github.com/dillsh/cve-project
git clone https://github.com/dillsh/vulnctl
git clone https://github.com/dillsh/cve-core
git clone https://github.com/dillsh/cve-gRPC
git clone https://github.com/dillsh/ci-cd-templates
```

Expected layout:
```
workspace/
├── cve-project/
├── vulnctl/
├── cve-core/
├── cve-collector*/
├── cve-gRPC/
└── ci-cd-templates/
```

> **Note:** The collector service (`cve-collector`) is a private repository.
> The ingestion layer is intentionally decoupled — the public gRPC contract
> ([cve-gRPC](https://github.com/dillsh/cve-gRPC)) defines everything
> `cve-core` expects from a collector, so you can bring your own implementation.

### 2. Set the PostgreSQL password

```bash
cd workspace/cve-project
mkdir -p secrets
echo "your-secure-password" > secrets/postgres_password.txt
```

### 3. Configure secrets and environment

All sensitive values are passed to containers via Docker secrets files in `secrets/`.

```bash
# Grafana admin password
echo "your-grafana-password" > secrets/grafana_admin_password.txt

# Admin API key — used by cve-core (auth), cve-collector (outgoing calls), vulnctl
echo "$(openssl rand -hex 32)" > secrets/api_key_admin.txt

# Primary AI provider API key — required when AI_AGENT=true
# echo "sk-ant-..." > secrets/ai_api_key.txt          # Anthropic
# echo "gsk_..."   > secrets/ai_api_key.txt          # Groq / Together.ai

# Fallback AI provider API key — required when AI_FALLBACK_PROVIDER is set
# echo "sk-ant-..." > secrets/ai_fallback_api_key.txt

# NVD API key (optional, improves sync speed) — only if you use the private collector
# echo "your-nvd-key" > secrets/nvd_api_key.txt
```

Environment variables (non-secret) go in `.env` (copy from `env.sample`):

```bash
cp env.sample .env
```

**General**

| Variable | Default | Description |
|---|---|---|
| `LOG_LEVEL` | `INFO` | `DEBUG` / `DEBUG_QUIET` / `INFO` / `WARNING` / `ERROR` |
| `ENVIRONMENT` | `development` | `development` / `staging` / `production` |

**Temporal**

| Variable | Default | Description |
|---|---|---|
| `TASK_QUEUE` | `cve-collector` | Temporal task queue name |
| `CONNECT_ATTEMPTS` | `30` | Connection retries to Temporal on startup |
| `CONNECT_RETRY_DELAY` | `30` | Delay (seconds) between connection retries |
| `MAX_EXECUTION_TIME` | `30` | Max workflow execution time (minutes) |
| `MAX_CONCURRENT_ACTIVITIES` | `5` | Max activities running concurrently |
| `SCAN_HEARTBEAT_TIMEOUT` | `0` | Activity heartbeat timeout in seconds (`0` = disabled) |
| `SCAN_ACTIVITY_RETRIES` | `1` | Max retries for collection activities |
| `WORKER_GRACEFUL_SHUTDOWN_TIMEOUT` | `60` | Seconds to wait for in-flight activities on shutdown |

**cve-collector gRPC server**

| Variable | Default | Description |
|---|---|---|
| `GRPC_MAX_WORKERS` | `10` | Thread pool size for the collector's own gRPC server |
| `GRPC_GRACEFUL_SHUTDOWN_TIMEOUT` | `10` | Seconds to wait for in-flight gRPC calls on shutdown |

**CVE collection**

| Variable | Default | Description |
|---|---|---|
| `SOURCES` | `["github"]` | CVE data sources to collect from |
| `CHUNK_SIZE` | `500` | CVEs sent to cve-core per gRPC call |
| `COLLECT_AND_REGISTER_TIMEOUT_MINUTES` | `60` | Max duration of a collection activity (minutes) |
| `CPE_SYNC_TIMEOUT_MINUTES` | `360` | Max duration of a CPE dictionary sync activity (minutes) |

**Pipeline debug & storage paths** _(host-side volume mounts)_

| Variable | Default | Description |
|---|---|---|
| `PIPELINE_DEBUG_DIR` | _(empty)_ | Path **inside the container** where JSON stage snapshots are written. Must match the mount target below. Leave empty to disable. |
| `PIPELINE_DEBUG_HOST_DIR` | `./pipeline_debug` | Host path mounted at `/data/pipeline_debug` inside the container |
| `RESULTS_HOST_DIR` | `./storage/results` | Host path for `collect-ids` per-CVE result files |
| `SEEDS_HOST_DIR` | `./storage/seeds` | Host path for seed files passed to CLI commands |

**Email notifications** 
| Variable | Default | Description |
|---|---|---|
| `NOTIFY_EMAIL_ENABLED` | `false` | Enable email alerts |
| `NOTIFY_EMAIL_SMTP_HOST` | — | SMTP server host |
| `NOTIFY_EMAIL_SMTP_PORT` | `587` | SMTP server port |
| `NOTIFY_EMAIL_SMTP_USER` | — | SMTP username |
| `NOTIFY_EMAIL_FROM` | — | Sender address |
| `NOTIFY_EMAIL_TO` | — | Recipient address(es), comma-separated |
| `NOTIFY_EMAIL_SMTP_PASSWORD` | — | SMTP password — put in `secrets/notify_email_smtp_password.txt` |

**Telegram notifications** 
| Variable | Default | Description |
|---|---|---|
| `NOTIFY_TELEGRAM_ENABLED` | `false` | Enable telegram alerts |
| `NOTIFY_TELEGRAM_CHAT_ID` | — | Telegram chat id host |
| `NOTIFY_TELEGRAM_BOT_TOKEN` | — | Telegram token — put in `secrets/notify_telegram_bot_token.txt` |

**AI agents — primary provider**

| Variable | Default | Description |
|---|---|---|
| `AI_AGENT` | `false` | Enable AI-powered enrichment agents |
| `AI_PROVIDER` | `anthropic` | `anthropic` or `openai_compat` (Groq, Together.ai, Ollama) |
| `AI_MODEL` | — | Model ID, e.g. `claude-haiku-4-5-20251001` or `llama-3.3-70b-versatile` |
| `AI_API_KEY` | — | API key — put in `secrets/ai_api_key.txt` |
| `AI_BASE_URL` | — | Provider endpoint — required when `AI_PROVIDER=openai_compat` |

Examples:
- **Anthropic:** `AI_PROVIDER=anthropic`, `AI_MODEL=claude-haiku-4-5-20251001`, key in `secrets/ai_api_key.txt`
- **Groq:** `AI_PROVIDER=openai_compat`, `AI_MODEL=llama-3.3-70b-versatile`, `AI_BASE_URL=https://api.groq.com/openai/v1`, key in `secrets/ai_api_key.txt`

**AI agents — fallback provider** _(optional)_

Used when the primary provider hits a rate limit or returns a transient error.

| Variable | Default | Description |
|---|---|---|
| `AI_FALLBACK_PROVIDER` | — | `anthropic` or `openai_compat`. Empty = no fallback |
| `AI_FALLBACK_MODEL` | — | Model ID for the fallback provider |
| `AI_FALLBACK_API_KEY` | — | API key — put in `secrets/ai_fallback_api_key.txt` |
| `AI_FALLBACK_BASE_URL` | — | Provider endpoint — required when `AI_FALLBACK_PROVIDER=openai_compat` |
| `AI_RATE_LIMIT_COOLDOWN` | `60` | Seconds before retrying primary after a rate-limit switch |
| `AI_REQUEST_DELAY` | `0` | Seconds to sleep before each request (Groq free tier: try `1`–`2`) |

Failure modes:
- **Rate limit** (sticky): all queries switch to fallback for `AI_RATE_LIMIT_COOLDOWN` seconds, then primary is retried.
- **Transient error** (non-sticky): only the failing query retries on fallback; the next query goes back to primary.

### 4. Build all service images

```bash
task build
# or: docker compose --profile cli build
```

### 5. Seed the cvelistV5 volume (first time only)

The collector stores the CVE git repository in a Docker volume so it survives container rebuilds.
If you don't have a local clone yet:

```bash
git clone https://github.com/CVEProject/cvelistV5 /path/to/cvelistV5
```

> This is a large repository (~3 GB). The initial clone may take several minutes.

Then copy it into the Docker volume once:

```bash
docker volume create cve-project_cvelistv5_data
docker run --rm \
  -v /path/to/cvelistV5:/src:ro \
  -v cve-project_cvelistv5_data:/dst \
  alpine sh -c "cp -r /src/. /dst/"
```

### 6. Start the stack

```bash
task du
# or: docker compose up -d
```

Alembic migrations on cve-core run automatically on start.

### 7. Seed synonym groups (first time only)

After the first migration, populate vendor and product synonym groups from the existing CPE dictionary:

```bash
grpcurl -plaintext \
  -import-path ../cve-gRPC \
  -proto cve/v1/synonym_service.proto \
  -H "x-api-key: $(cat secrets/api_key_admin.txt)" \
  -d '{}' \
  localhost:50051 cve.v1.SynonymService/SeedSynonymGroupsFromCPE
```

> This is a one-time full-table seed (~23K vendor groups, ~145K product groups for the full NVD dictionary).
> Subsequent incremental syncs are handled automatically by the Kafka → Temporal pipeline.

### 9. Query CVEs

```bash
# Show CVEs from the last 24 hours (no API key required)
docker compose run --rm vulnctl cve last

# Show CVEs from the last 3 days, save to file
docker compose run --rm vulnctl cve last --days 3 --output cves.json
```

Admin operations (require access to the private collector repository):

```bash
# Collect specific CVEs by ID
task cli -- collect-ids CVE-2024-1234 CVE-2024-5678
# or: docker compose exec cve-collector uv run python -m src.cli collect-ids CVE-2024-1234 CVE-2024-5678
```

Result files from `collect-ids` are written to `./storage/results/` on the host.
Override the path with `RESULTS_HOST_DIR=/your/path` in `.env`.

---

## Observability

| Service | URL | Description |
|---|---|---|
| Grafana | http://localhost:3000 | Dashboards, metrics and log explorer (admin / password from `secrets/grafana_admin_password.txt`) |
| VictoriaMetrics | http://localhost:8428 | Metrics storage (Prometheus-compatible) |
| VictoriaLogs | http://localhost:9428 | Log storage |
| Temporal UI | http://localhost:8233 | Workflow monitoring |
| Kafka UI | http://localhost:9093 | Kafka topic and message browser |

**Logs:** Container stdout/stderr is collected by **Vector** and stored in **VictoriaLogs**.
To explore: Grafana → Explore → datasource **VictoriaLogs**.

**Metrics:** `cve-core` (`:8000/metrics`) and `cve-collector` (`:8001/metrics`) expose Prometheus metrics scraped by **VictoriaMetrics**.
To explore: Grafana → Explore → datasource **VictoriaMetrics**, or http://localhost:8428/vmui.

---

## Taskfile

| Task | Description |
|---|---|
| `task du` | `docker compose up -d` |
| `task ds` | `docker compose stop` |
| `task dd` | `docker compose down` |
| `task ddv` | `docker compose down -v` (removes volumes) |
| `task build` | Build all images (includes `vulnctl` via `cli` profile) |
| `task cli -- <cmd>` | Run admin CLI inside the running `cve-collector` container |
| `task db-backup` | Dump `vulnerabilities` DB to `./backups/vulnerabilities.sql` |

---

## DB Backup & Restore

**Backup:**
```bash
task db-backup
# or: docker compose exec postgres pg_dump -U cve-user vulnerabilities > ./backups/vulnerabilities.sql
```

**Restore** happens automatically on first start if `./backups/vulnerabilities.sql` exists.

---
