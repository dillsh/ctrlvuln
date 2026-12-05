# CVE Project

A self-hosted, multi-service CVE monitoring platform built around fault-tolerant Temporal workflows and AI-assisted CPE resolution. Tracks the official CVE feed, normalizes free-form vendor/product data against the NVD CPE dictionary, and exposes a gRPC/REST API for querying recent vulnerabilities by product or vendor.

→ public [REST API reference](https://github.com/dillsh/cve-core#rest-api)

---

- [Why It Exists](#why-it-exists)
- [Tech Stack](#tech-stack)
- [Architecture](#architecture)
- [Testing](#testing)
- [Repositories](#repositories)
- [Development](#development)
  - [Prerequisites](#prerequisites)
  - [Getting Started](#getting-started)
  - [Local Package Index (devpi)](#local-package-index-devpi)
  - [Observability](#observability)
  - [Taskfile](#taskfile)
  - [DB Backup & Restore](#db-backup--restore)

---

## Why It Exists

[CVEProject/cvelistV5](https://github.com/CVEProject/cvelistV5) is the authoritative
source for newly disclosed vulnerabilities — entries appear there within hours of
publication. But it is impractical to monitor manually: it grows by thousands of records
per day and is authored by humans, so formats vary widely and product names are
inconsistent.

This system automates the full pipeline: ingestion from the CVE feed → normalization
against the NVD CPE dictionary → storage and querying via a gRPC/REST API.

Where product names cannot be resolved deterministically, AI agents translate free-form
vendor/product strings into canonical CPE identifiers, drawing on a continuously
maintained synonym database. Where the pipeline fails mid-run, Temporal retries from
the failed activity rather than restarting from scratch.

---

## Tech Stack

| Component | Technology |
|---|---|
| Language | Python 3.12 |
| Workflow orchestration | Temporal (`temporalio`) |
| Service communication | gRPC (`grpcio`, `protobuf`) |
| Messaging | Apache Kafka (`aiokafka`) |
| Storage | PostgreSQL + Alembic |
| AI agents | Anthropic / OpenAI-compatible (`anthropic`, `openai`) |
| Observability | Prometheus, VictoriaMetrics, VictoriaLogs, Grafana, Vector |
| Containerization | Docker, Docker Compose |
| Package management | uv, devpi (local PyPI mirror) |
| CI/CD | GitHub Actions |
| Config & validation | Pydantic, pydantic-settings |
| Testing | pytest, pytest-asyncio |

---

## Architecture

```
  CVEProject/cvelistV5          NVD CPE Dictionary
          |                              |
          ▼                              ▼
  [ cve-collector ]         [ cve-maintenance ]
  Temporal workflows        Temporal workflows
  collect & normalize       CPE sync, alias resolution
                      |                         |
                     gRPC                      gRPC
                      |                         |
                      └────── [ cve-core ] ─────┘
                               PostgreSQL
                               gRPC + REST API
                                     |
                                 Kafka events
                                     |
                            [ cve-notifications ]
                            alert delivery
```

- **cve-core** — central storage domain: PostgreSQL as the single source of truth, exposed via gRPC and REST for typed, versioned contracts consumed by all other services
- **cve-collector** — ingestion domain: pulls from the CVE git repository, normalizes product data with AI agents, orchestrated by Temporal so individual activity failures trigger retries rather than full pipeline restarts; exposes an admin CLI reachable via `docker compose exec`
- **cve-maintenance** — support domain: manages the NVD CPE dictionary lifecycle independently of ingestion, so canonical data can be updated and re-enrichment triggered without re-collecting the CVE feed; orchestrated by Temporal
- **cve-notifications** — delivery domain: consumes CVE events from Kafka, decoupling alert delivery from core pipeline latency

---

## Testing

| Layer | Scope | When |
|---|---|---|
| Unit tests | Pure logic, no external dependencies | Pre-commit + CI on every PR |
| Integration tests | Live Temporal + PostgreSQL + gRPC | `task pre-release-tests` |
| Workflow tests | Temporal workflows with mocked activities | `task pre-release-tests` |
| Contract tests | Live HTTP against external registries and NVD API; skip gracefully on network errors or rate limits | `task pre-release-tests` |
| E2E pipeline checks | Enrichment stages end-to-end (CPE resolution, source parsing, normalisation) | `task pre-release-tests` |

---

## Repositories

| Repository | Description |
|---|---|
| [cve-project](https://github.com/dillsh/cve-project) | Infrastructure & orchestration (this repo) |
| [cve-core](https://github.com/dillsh/cve-core) | Core storage service (PostgreSQL, gRPC, REST) |
| [cve-collector](https://github.com/dillsh/cve-collector) | CVE ingestion service with Temporal workflows |
| [cve-maintenance](https://github.com/dillsh/cve-maintenance) | CPE sync, synonym resolution, re-enrichment |
| [cve-notifications](https://github.com/dillsh/cve-notifications) | Alert delivery service |
| [cve-gRPC](https://github.com/dillsh/cve-gRPC) | gRPC API contracts (Protobuf) |
| [ci-cd-templates](https://github.com/dillsh/ci-cd-templates) | Shared CI/CD pipeline templates |

---

## Development

### Prerequisites

- Docker & Docker Compose
- [Task](https://taskfile.dev) (optional, for shortcut commands)

---

### Getting Started

#### 1. Clone all services into one directory

```bash
git clone https://github.com/dillsh/cve-project
git clone https://github.com/dillsh/cve-core
git clone https://github.com/dillsh/cve-collector
git clone https://github.com/dillsh/cve-maintenance
git clone https://github.com/dillsh/cve-notifications
git clone https://github.com/dillsh/cve-gRPC
git clone https://github.com/dillsh/ci-cd-templates
```

Expected layout:
```
workspace/
├── cve-project/       ← infrastructure & orchestration (this repo)
├── cve-core/
├── cve-collector/
├── cve-maintenance/
├── cve-notifications/
├── cve-gRPC/
└── ci-cd-templates/
```

#### 2. Configure environment and secrets

```bash
cd workspace/cve-project
cp env.sample .env
```

[`.env.sample`](.env.sample) documents all environment variables and lists the required secret files
(plain text files in `secrets/`). Create the files listed there before starting the stack.

#### 3. Build all service images

```bash
task build # or: docker compose build
```

#### 4. Seed the cvelistV5 volume (first time only)

The collector stores the CVE git repository in a Docker volume so it survives container rebuilds.

```bash
git clone https://github.com/CVEProject/cvelistV5 /path/to/cvelistV5
```

> This is a large repository (~3 GB). The initial clone may take several minutes.

Copy it into the Docker volume once:

```bash
docker volume create cve-project_cvelistv5_data
docker run --rm \
  -v /path/to/cvelistV5:/src:ro \
  -v cve-project_cvelistv5_data:/dst \
  alpine sh -c "cp -r /src/. /dst/"
```

#### 5. Start the stack

```bash
task du # or: docker compose up -d
```

Alembic migrations on cve-core run automatically on start.

#### 6. Sync CPE dictionary and seed synonym groups

```bash
task cpes
```

Downloads the NVD CPE dictionary and populates vendor/product synonym groups (~23K vendor groups,
~145K product groups). Subsequent incremental syncs run automatically via Temporal schedules
in cve-maintenance.

#### 7. Collect CVEs

```bash
# Collect specific CVEs by ID
task cid -- CVE-2024-1234 CVE-2024-5678
# or: docker compose exec cve-collector uv run python -m src.cli cve collect CVE-2024-1234

# Collect all CVEs in a time window
task ctw -- --since 2024-06-01T00:00:00
# or with an end bound: task ctw -- --since 2024-06-01T00:00:00 --until 2024-06-07T00:00:00
```

---

### Local Package Index (devpi)

[devpi](https://devpi.net) runs as part of the stack as a local PyPI mirror on port `3141`. All service images are built with `--index-url` pointing to it so packages are cached locally and builds stay reproducible without hitting PyPI on every run. Dockerfiles replace `localhost:3141` with `host.docker.internal:3141` automatically via `sed` so the same lock file works both locally and inside the build context.

**Secret:** create `secrets/devpi_password.txt` before starting (covered by `.env.sample`). The root user is initialized automatically on first start.

**First-time index setup** (run once after the first `task du`):

```bash
pip install devpi-client
devpi use http://localhost:3141
devpi login root --password=$(cat secrets/devpi_password.txt)
devpi index -c root/internal
devpi use root/internal
```

---

### Observability

| Service | URL | Notes |
|---|---|---|
| Grafana | http://localhost:3000 | Dashboards, metrics, log explorer (password in `secrets/grafana_admin_password.txt`) |
| VictoriaMetrics | http://localhost:8428 | Prometheus-compatible metrics storage |
| VictoriaLogs | http://localhost:9428 | Log storage |
| Temporal UI | http://localhost:8233 | Workflow monitoring |
| Kafka UI | http://localhost:9093 | Kafka topic and message browser |
| cAdvisor | http://localhost:8081 | Per-container CPU/memory metrics (scraped by VictoriaMetrics) |

**Logs:** Container stdout/stderr is collected by **Vector** and stored in **VictoriaLogs**.
Explore via Grafana → Explore → datasource **VictoriaLogs**.

**Metrics:** `cve-core` (`:8000/metrics`) and `cve-collector` (`:8001/metrics`) expose Prometheus metrics scraped by **VictoriaMetrics**.
Explore via Grafana → Explore → datasource **VictoriaMetrics**, or http://localhost:8428/vmui.

---

### Taskfile

| Task | Description |
|---|---|
| `task du` | `docker compose up -d` |
| `task ds` | `docker compose stop` |
| `task dd` | `docker compose down` |
| `task ddv` | `docker compose down -v` (removes volumes) |
| `task build` | Build all service images |
| `task deploy` | Pull all repos, rebuild images, restart services |
| `task cid -- <CVE-ID...>` | Collect specific CVEs by ID |
| `task ctw -- --since <datetime>` | Collect CVEs in a time window |
| `task cpes` | Trigger CPE dictionary sync (cve-maintenance) |
| `task nrs` | Export unresolved vendor/product synonyms from DB |
| `task rs` | Import resolved synonyms into DB |
| `task backup` | Dump `vulnerabilities` DB to `../backups/` |
| `task it` | Run integration tests (cve-collector) |
| `task e2e -- <target>` | Run E2E pipeline checks (`cpe`, `sources`, `norm`) |
| `task pre-release-tests` | Run all non-CI test suites with consolidated summary |
| `task add-collect-sched -- <name> --cron <expr>` | Add a recurring CVE collection schedule |
| `task add-nvd-sched -- <name> --cron <expr>` | Add a recurring NVD CPE sync schedule |
| `task add-export-sched -- <name> --cron <expr>` | Add a recurring synonym export schedule |
| `task add-import-sched -- <name> --cron <expr>` | Add a recurring canonical import schedule |
| `task sched-del -- <name>` | Delete a Temporal schedule by name |

---

### DB Backup & Restore

**Backup:**
```bash
task backup
# Saves to: ../backups/vulnerabilities_<timestamp>.sql
```

**Restore:**
```bash
docker compose exec -T postgres psql -U cve-user vulnerabilities \
  < ../backups/vulnerabilities_<timestamp>.sql
```
