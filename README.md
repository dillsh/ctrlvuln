# CtrlVuln

A self-hosted platform for checking recent vulnerabilities by product and version. CtrlVuln ingests [official CVE records](https://github.com/CVEProject/cvelistV5), enriches them with [NVD CPE data](https://nvd.nist.gov/products/cpe), and selectively reprocesses affected records when verified product mappings are added.

Project domain: `ctrlvuln.dev`

[REST API](https://github.com/dillsh/cve-core#rest-api) · [Architecture](#architecture) · [Run locally](#getting-started)

## Try the REST API

**Does PHP File Manager 1.6.1 match a recent CVE?**

[Try this query on the public API](https://ctrlvuln.dev/api/v1/cves/by-product?vendor=dulldusk&product=phpfm&version=1.6.1) (planned deployment).

If the demo is unavailable, try again later or [run the stack locally](#getting-started). To reproduce the local result, complete the [re-enrichment example](#try-re-enrichment-with-a-verified-mapping) and run:

```bash
curl --fail --silent --show-error --get 'http://localhost:8080/api/v1/cves/by-product' \
  --data-urlencode 'vendor=dulldusk' \
  --data-urlencode 'product=phpfm' \
  --data-urlencode 'version=1.6.1'
```

Example response excerpt after re-enrichment:

```json
{
  "resolved_as": [{"vendor": "dulldusk", "product": "phpfilemanager"}],
  "queried_version": "1.6.1",
  "cves": [
    {
      "cve_id": "CVE-2026-72592",
      "affected": [
        {
          "vendor": "dulldusk",
          "product": "phpfm",
          "versions": ["1.6.1"],
          "cpes": ["cpe:2.3:a:dulldusk:phpfilemanager:1.6.1:*:*:*:*:*:*:*"]
        }
      ]
    }
  ]
}
```

CtrlVuln resolved the alias `phpfm` to `phpfilemanager` and matched version `1.6.1` using a CPE from the NVD dictionary. The live query may return an empty list once the record ages out of the configured search window. The full response includes coverage notes, available CVSS scores, and a link to the original CVE record.

**Coverage.** CtrlVuln collects new and updated records from the [official CVE List](https://github.com/CVEProject/cvelistV5). By default, collection requires at least one CVSS score of 8.0 or higher. Product search uses a configurable window based on when records were last updated in CtrlVuln (7 days by default, including updates from re-enrichment). An empty result means no stored record matched the query within that window.

**Version matching.** CtrlVuln can expand SemVer and CalVer ranges and use versions explicitly listed in a CVE record. Coverage for other versioning schemes may be incomplete. When you supply a version, the API matches it against the CPE version field. Follow `source_url` to check whether the CVE applies to your specific build, platform, or configuration.

To browse recent updates across products, use [the recent CVEs endpoint](https://github.com/dillsh/cve-core#rest-api).

---

- [Why It Exists](#why-it-exists)
- [Architecture](#architecture)
- [Tech Stack](#tech-stack)
- [Testing](#testing)
- [Repositories](#repositories)
- [Development](#development)
  - [Prerequisites](#prerequisites)
  - [Getting Started](#getting-started)
    - [Minimal Stack](#minimal-stack)
      - [Enrich CVEs with the NVD Dictionary](#enrich-cves-with-the-nvd-dictionary)
      - [Try Re-enrichment with a Verified Mapping](#try-re-enrichment-with-a-verified-mapping)
    - [Full Stack](#full-stack)
      - [Publish the API over HTTPS](#publish-the-api-over-https)
      - [Collect More CVEs](#collect-more-cves)
  - [Local Package Index (devpi)](#local-package-index-devpi)
  - [Observability](#observability)
  - [Taskfile](#taskfile)
  - [DB Backup & Restore](#db-backup--restore)

---

## Why It Exists

CtrlVuln focuses on a short question:

> **Are there any recent vulnerabilities affecting my version of this product?**

The official [CVE List feed](https://github.com/CVEProject/cvelistV5) publishes and updates too many records to track by hand. Vendor and product names in those records can also differ from the identifiers in the NVD CPE dictionary, so a search by name alone can miss relevant records.

During ingestion, the collector looks up vendor and product names in CtrlVuln's own database of verified mappings. The database grows as the collector encounters new names and verified mappings are imported.

Unresolved names go through a separate review pipeline. One LLM agent proposes a match against the NVD CPE dictionary, and a second independently validates the proposal. Ambiguous matches go to manual review. The two agents run as separate scheduled tasks in the operator's AI platform account, outside the Docker Compose stack. See [deployment and agent instructions in cve-maintenance](https://github.com/dillsh/cve-maintenance#deployment-and-alias-review).

Collection continues while names are being resolved. After importing a verified mapping, CtrlVuln re-enriches recent CVE records that match it.

---

## Architecture

```mermaid
flowchart LR
    Feed["Official CVE feed"] --> Collector["cve-collector<br/>Collect and enrich"]
    NVD["NVD CPE dictionary"] --> Maintenance["cve-maintenance<br/>Sync and import"]
    Maintenance -->|"Pending aliases"| Review["Google Drive<br/>External review"]
    Review -->|"Reviewed mappings"| Maintenance
    Maintenance -->|"Temporal: trigger re-enrichment"| Collector
    Collector -->|"gRPC: look up and register"| Core["cve-core<br/>PostgreSQL"]
    Maintenance -->|"gRPC: sync and update mappings"| Core
    Core -->|"REST"| Client["API clients"]
    Collector -->|"Pipeline events"| Kafka["Kafka"]
    Maintenance -->|"Maintenance events"| Kafka
    Kafka --> Notifications["cve-notifications"]
    Notifications --> Channels["Slack / Discord"]
```

- **[cve-collector](https://github.com/dillsh/cve-collector)** collects, enriches, and registers CVEs. [Temporal](https://temporal.io/) orchestrates scheduled collection and selective re-enrichment.
- **[cve-core](https://github.com/dillsh/cve-core)** owns CVE records, product identities, aliases, and version sources. Workers use gRPC, and external clients query the REST API.
- **[cve-maintenance](https://github.com/dillsh/cve-maintenance)** syncs the NVD CPE dictionary and runs the export and import workflows for alias review.
- **[cve-notifications](https://github.com/dillsh/cve-notifications)** consumes operational events and delivers them to Slack or Discord.

### How re-enrichment works

When a verified vendor or product mapping is added, CtrlVuln looks for matching CVEs
within the configured time window and reprocesses those records. The
[PHP File Manager walkthrough](#try-re-enrichment-with-a-verified-mapping) shows
how a new mapping adds affected versions from the NVD dictionary.

During reprocessing, CtrlVuln adds detail about affected products and versions
while preserving the original CVE's CPEs unchanged. Version checks apply to dictionary
and generated candidates. In the Azure AI Foundry example below, the source CPE
retains its wildcard version.
[Source record for CVE-2026-108456](https://github.com/CVEProject/cvelistV5/blob/main/cves/2026/108xxx/CVE-2026-108456.json)

```json
{
  "vulnerable": true,
  "criteria": "cpe:2.3:a:microsoft:azure_ai_foundry:*:*:*:*:*:*:*:*",
  "versionStartIncluding": "-"
}
```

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

#### Minimal Stack

The quickstart runs the minimal stack on Linux AMD64 using service images published to GHCR.

##### 1. Clone the project repository

```bash
git clone https://github.com/dillsh/cve-project
cd cve-project
```

##### 2. Configure the stack

Copy [`.env.quickstart.sample`](.env.quickstart.sample) and define
`quickstart_compose` in your shell. The function reads your settings and the
pinned image references from [`deploy/demo.images.env`](deploy/demo.images.env).

```bash
test -f .env.quickstart || cp .env.quickstart.sample .env.quickstart

quickstart_compose() {
  docker compose --env-file .env.quickstart --env-file deploy/demo.images.env \
    -f compose.quickstart.yaml -f compose.images.minimal.yaml "$@"
}
```

In `.env.quickstart`, set `AI_1_PROVIDER` to `anthropic` or `openai_compat`
and set `AI_1_MODEL` to your provider's model ID. Set `AI_1_BASE_URL` to your
provider's API base URL for `openai_compat`. Leave it empty for `anthropic`.
The collector requires one configured AI provider at startup.

Create the secret files under `secrets/quickstart/`.

| File | Value |
|---|---|
| `postgres_password.txt` | Required. Local PostgreSQL password. |
| `api_key_admin.txt` | Required. Key used for admin API calls between services. |
| `ai_1_api_key.txt` | Required. API key for the configured AI provider. |
| `nvd_api_key.txt` | May be empty. An NVD key speeds up the initial dictionary sync. |
| `github_token.txt` | May be empty. A GitHub token helps the collector retrieve release tags within the API [rate limits](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api). |

```bash
(
  umask 077
  mkdir -p secrets/quickstart
  test -s secrets/quickstart/postgres_password.txt || openssl rand -hex 32 > secrets/quickstart/postgres_password.txt
  test -s secrets/quickstart/api_key_admin.txt || openssl rand -hex 32 > secrets/quickstart/api_key_admin.txt
  touch secrets/quickstart/ai_1_api_key.txt secrets/quickstart/nvd_api_key.txt secrets/quickstart/github_token.txt
)
```

Open `secrets/quickstart/ai_1_api_key.txt` in an editor and paste the provider's
API key into the file. Fill in the NVD and GitHub files if using those tokens.

##### 3. Prepare the CVE List volume (first time only)

The collector keeps a local checkout of the [official CVE List](https://github.com/CVEProject/cvelistV5)
in a Docker volume. The initial clone is about 3 GB and may take several minutes.

```bash
git clone https://github.com/CVEProject/cvelistV5 ../cvelistV5
docker volume create ctrlvuln-quickstart_cvelistv5_data
docker run --rm \
  -v "$PWD/../cvelistV5:/src:ro" \
  -v ctrlvuln-quickstart_cvelistv5_data:/dst \
  alpine sh -c "cp -r /src/. /dst/"
```

<a name="run-the-published-collector-image"></a>
<a name="run-the-published-images"></a>

##### 4. Start the stack

[`deploy-demo-minimal.sh`](scripts/deploy-demo-minimal.sh) checks the local configuration,
pulls the pinned images, and starts the stack. Public GHCR packages can be
pulled anonymously. For private packages, log in to GHCR with package read access.

```bash
./scripts/deploy-demo-minimal.sh
quickstart_compose ps
quickstart_compose logs --tail=40 cve-core cve-collector cve-maintenance
```

Wait for core to finish its database migrations and for both workers to connect
to Temporal.

To deploy a later release, update the relevant digests in
[`deploy/demo.images.env`](deploy/demo.images.env) using the GitHub Actions build
summaries. On the server, run `git pull --ff-only` and rerun the deploy script.

##### 5. Collect one CVE and query the API

Once [cve-core](https://github.com/dillsh/cve-core) and the
[cve-collector](https://github.com/dillsh/cve-collector) worker are ready, load the
first PHP File Manager CVE used in [Try the REST API](#try-the-rest-api).

```bash
quickstart_compose exec cve-collector uv run --no-sync python -m src.cli cve collect CVE-2026-72592
```

After collection finishes, request recently updated CVEs from the local database.

```bash
curl --fail --silent --show-error 'http://localhost:8080/api/v1/cves/last?days=1'
```

Look for `CVE-2026-72592` in the response's `cves` array.

##### Enrich CVEs with the NVD Dictionary

To enable dictionary-backed enrichment, sync the NVD CPE dictionary and seed the
vendor and product synonym groups.

The first sync downloads the full NVD dictionary and can take several hours without an API key.
[`CPE_SYNC_TIMEOUT_MINUTES`](.env.quickstart.sample) is set to 240 minutes in the sample configuration to allow time for this download.

```bash
quickstart_compose exec cve-maintenance uv run --no-sync python -m src.cli cpe sync
```

Subsequent incremental syncs can run
via Temporal schedules in [cve-maintenance](https://github.com/dillsh/cve-maintenance).

##### Try Re-enrichment with a Verified Mapping

Run this on a fresh installation after the NVD dictionary sync and its
`seed-name-groups-*` child finish in the [Temporal UI](http://localhost:8233).
The example uses two PHP File Manager CVEs whose source records call the product
`phpfm`. Both pass the default collection threshold.

This example uses the NVD dictionary available at the time of testing. If NVD changes the product's canonical name, check the current dictionary and update the mapping in step 2. The returned CPEs may also change.

**1. Collect the records and inspect the baseline.**

```bash
quickstart_compose exec cve-collector uv run --no-sync python -m src.cli \
  cve collect CVE-2026-72592 CVE-2026-72593

curl --fail --silent --show-error 'http://localhost:8080/api/v1/cves/last?days=1'
```

Find both CVE IDs and inspect `affected[].versions` for `phpfm`. The recent-list
endpoint can show the stored records before the product alias is resolved.
In the test run, the collector found PHP File Manager's GitHub tags and the
baseline showed versions from `1.7.0` through `1.8.0`. The list can vary with
[version source availability](https://github.com/dillsh/cve-collector#version-sources).

**2. Add the verified mapping and reprocess the same records.**

```bash
quickstart_compose exec cve-maintenance uv run --no-sync python -m src.cli \
  synonyms add --type p --vendor dulldusk --alias phpfm --canonical phpfilemanager

quickstart_compose exec cve-collector uv run --no-sync python -m src.cli \
  cve collect CVE-2026-72592 CVE-2026-72593
```

This manual run applies the new mapping immediately.

**3. Compare the API results.**

```bash
curl --fail --silent --show-error 'http://localhost:8080/api/v1/cves/last?days=1'
curl --fail --silent --show-error --get 'http://localhost:8080/api/v1/cves/by-product' \
  --data-urlencode 'product=phpfm' \
  --data-urlencode 'version=1.6.1'
```

For this check, look for `phpfilemanager` in `resolved_as` and the NVD CPE
`cpe:2.3:a:dulldusk:phpfilemanager:1.6.1:*:*:*:*:*:*:*` in `affected[].cpes`.
This entry comes from the NVD dictionary. The rest of the version list can vary
with the availability of published releases.

---

#### Full Stack

The [full Compose stack](docker-compose.yaml) adds Kafka, notifications and
[observability](#observability). It uses the four service images pinned in
[`deploy/demo.images.env`](deploy/demo.images.env).

Copy the full [`.env.sample`](.env.sample) to `.env` and configure the AI provider,
model, and at least one Slack or Discord webhook. Fill in the PostgreSQL password,
admin API key, primary AI key, and Grafana password under `secrets/` using the
file names listed in the template. For unused integrations, create empty files
for the optional AI keys, NVD and GitHub tokens, and Google OAuth credentials.
See the [maintenance guide](https://github.com/dillsh/cve-maintenance#deployment-and-alias-review)
to enable alias review.

Set `GRAFANA_ADMIN_USER` in `.env` to choose the Grafana administrator's login
on first startup (default: `admin`). Grafana keeps the existing login when
the `grafana_data` volume already contains its database.

Prepare the `cve-project_cvelistv5_data` volume with a CVE List checkout. Use
that volume name in the [CVE List preparation step](#3-prepare-the-cve-list-volume-first-time-only).

If the minimal stack is running on this host, stop it first to free ports
`8080` and `8233`. Run this from the minimal stack's checkout using the
[`quickstart_compose` function](#2-configure-the-stack):

```bash
quickstart_compose stop
```

From the full stack's `cve-project` checkout, run:

```bash
./scripts/deploy.sh
```

To apply a later release, run `git pull --ff-only` followed by the same script.

##### Publish the API over HTTPS

Point the DNS `A` record for `ctrlvuln.dev` to the server's public IPv4
address. Add an `AAAA` record if the server is reachable over public IPv6.
For Cloudflare DNS, select **DNS only** so requests reach Caddy directly.
Allow inbound TCP ports `80` and `443` in the cloud firewall.

Set `COMPOSE_PROFILES=public-api` in the server's `.env` and run
`./scripts/deploy.sh`. [Caddy](deploy/Caddyfile) obtains and renews the TLS
certificate and forwards GET requests to the two public REST endpoints.
The other published ports listen on loopback and can be reached over SSH
port forwarding. Keep the `caddy_data` volume to retain certificates.

From another machine, check the public endpoint:

```bash
curl -fsS 'https://ctrlvuln.dev/api/v1/cves/last?days=1&limit=1'
```

##### Collect More CVEs

Use `task cid` for specific IDs or `task ctw` for a time window.

```bash
task cid -- CVE-2026-72592
task ctw -- --since 2026-06-20T14:00:00 --until 2026-06-23T18:00:00
```

[`CVE_PRODUCT_LOOKBACK_DAYS`](.env.sample) sets the shared lookback for product search and
re-enrichment (default 7 days). [`CVE_RECENT_LIST_MAX_DAYS`](.env.sample) caps how far back
the public recent CVE list can look (default 3 days).

### Local Package Index (devpi)

The full Compose file provides [devpi](https://devpi.net) as a local package
index on port `3141`. Create `secrets/devpi_password.txt` before starting the service.
The Dockerfiles use the PyPI dependencies pinned in their lockfiles.

```bash
docker compose up -d devpi
pip install devpi-client
devpi use http://localhost:3141
devpi login root --password="$(cat secrets/devpi_password.txt)"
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

**Metrics:** [cve-core](https://github.com/dillsh/cve-core) (`:8000/metrics`) and [cve-collector](https://github.com/dillsh/cve-collector) (`:8001/metrics`) expose Prometheus metrics scraped by **VictoriaMetrics**.
Explore via Grafana → Explore → datasource **VictoriaMetrics**, or http://localhost:8428/vmui.

---

### Taskfile

| Task | Description |
|---|---|
| `task du` | `docker compose up -d` |
| `task ds` | `docker compose stop` |
| `task dd` | `docker compose down` |
| `task ddv` | `docker compose down -v` (removes volumes) |
| `task build` | Build service images from sibling source checkouts for development |
| `task deploy` | Deploy the full stack from pinned GHCR images |
| `task cid -- <CVE-ID...>` | Collect specific CVEs by ID |
| `task ctw -- --since <datetime>` | Collect CVEs in a time window |
| `task cpes` | Trigger CPE dictionary sync ([cve-maintenance](https://github.com/dillsh/cve-maintenance)) |
| `task nrs` | Export unresolved vendor/product synonyms from DB |
| `task rs` | Import resolved synonyms into DB |
| `task backup` | Dump `vulnerabilities` DB to `../backups/` |
| `task it` | Run integration tests ([cve-collector](https://github.com/dillsh/cve-collector)) |
| `task e2e -- <target>` | Run E2E pipeline checks (`cpe`, `sources`, `norm`) |
| `task pre-release-tests` | Run all non-CI test suites with consolidated summary |
| `task add-collect-sched -- <name> --cron <expr>` | Add a recurring CVE collection schedule |
| `task add-nvd-sched -- <name> --cron <expr>` | Add a recurring NVD CPE sync schedule |
| `task add-export-sched -- <name> --cron <expr>` | Add a recurring synonym export schedule |
| `task add-import-sched -- <name> --cron <expr>` | Add a recurring canonical import schedule |
| `task sched-del -- <name>` | Delete a Temporal schedule by name |

---

### DB Backup & Restore

Full Stack runs PostgreSQL 18 with a dedicated data volume. Keep database
backups in the `backups/` directory next to the `cve-project/` checkout.
To restore a SQL dump on first startup, place it at
`../backups/vulnerabilities.sql` before running `./scripts/deploy.sh` from
`cve-project/`. The PostgreSQL logs report when initialization and restore
complete. This automatic restore runs when the data volume is empty.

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
