# CVE Project

In progress, please wait...

An effective tool for keeping track of CVEs with the opportunity to check user technologies for vulnerabilities.
The main goal of the project is to provide a platform for CVE management and analysis.

---

## Overview

The system is based on a microservices architecture:

```
  [ cve-UI ]
      |
   REST / OpenAPI
      |
  [ vulnctl ]              ← CLI client & user domain
      |
    gRPC
      |
  [ cve-core ]             ← CVE storage domain
      |
    gRPC
      ↑
[ cve-collector ]          ← Ingestion domain (Temporal-based)
```

- **cve-core** — stores and manages CVE records in PostgreSQL
- **cve-collector** — collects CVE data from cvelistV5, orchestrated by Temporal
- **vulnctl** — CLI client for triggering collection and querying CVEs
- **cve-UI** — Web UI (planning)

---

## Repositories

- Infrastructure & orchestration (this one): https://github.com/dillsh/cve-project
- Core service: https://github.com/dillsh/cve-core
- Collector service: https://github.com/dillsh/cve-collector
- CLI client: https://github.com/dillsh/vulnctl
- gRPC API contracts: https://github.com/dillsh/cve-gRPC

---

## Prerequisites

- Docker & Docker Compose
- [Task](https://taskfile.dev) (optional, for shortcut commands)
- A local clone of [cvelistV5](https://github.com/CVEProject/cvelistV5) (for the first-time volume seed)

---

## Getting Started

### 1. Clone all services into one directory

```bash
git clone https://github.com/dillsh/cve-project
git clone https://github.com/dillsh/cve-core
git clone https://github.com/dillsh/cve-collector
git clone https://github.com/dillsh/vulnctl
```

Expected layout:
```
workspace/
├── cve-project/
├── cve-core/
├── cve-collector/
└── vulnctl/
```

### 2. Set the PostgreSQL password

```bash
cd workspace/cve-project
mkdir -p secrets
echo "your-secure-password" > secrets/postgres_password.txt
```

### 3. Configure secrets and environment

```bash
# Grafana admin password
echo "your-grafana-password" > secrets/grafana_admin_password.txt

# API key for admin access (used by cve-core, cve-collector, vulnctl)
echo "API_KEY_ADMIN=$(openssl rand -hex 32)" > .env
```

### 4. Build all service images

```bash
task build
# or: docker compose --profile cli build
```

### 5. Seed the cvelistV5 volume (first time only)

The collector stores the CVE git repository in a Docker volume so it survives container rebuilds.
Copy your local cvelistV5 clone into the volume once:

```bash
docker volume create cve-project_cvelistv5_data
docker run --rm \
  -v /path/to/your/cvelistV5:/src:ro \
  -v cve-project_cvelistv5_data:/dst \
  alpine sh -c "cp -r /src/. /dst/"
```

### 6. Start the stack

```bash
task du
# or: docker compose up -d
```

Alembic migrations on cve-core run automatically on start.

### 7. Trigger a CVE collection

```bash
docker compose run --rm vulnctl collect --since 2024-01-01
```

---

## Observability

| Service | URL | Description |
|---|---|---|
| Grafana | http://localhost:3000 | Dashboards, metrics and log explorer (admin / password from `secrets/grafana_admin_password.txt`) |
| VictoriaMetrics | http://localhost:8428 | Metrics storage (Prometheus-compatible) |
| VictoriaLogs | http://localhost:9428 | Log storage |
| Temporal UI | http://localhost:8233 | Workflow monitoring |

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
| `task build` | Build all images including `cli` profile |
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
