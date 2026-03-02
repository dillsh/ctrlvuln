# CVE Project
in progress, please wait...

---
## Overview

An effective tool for keeping track of CVEs with the opportunity to check user technologies for vulnerabilities.
The main goal of the project is to provide a platform for CVE management and analysis.
The system is based on the idea of microservices architecture and consists of:
```
  [ cve-UI ]
      |
   REST / OpenAPI
      |
  [ vulnctl ]              ← User & Auth domain
      |
    gRPC 
      |
  [ cve-core ]             ← CVE domain  
      |
    gRPC
      ↑
[ cve-collector ]          ← Ingestion / Update domain for heavy long processes
```

- cve-core - service storing and managing vulnerabilities data - in progress...
- cve-collector - data ingestion service - in progress...
- vulnctl: user & admin domain - in progress...
- cve-UI: Web UI - planning...

---
## Repositories
- Entrypoint for CVE project with infrastructure level (this one): https://github.com/dillsh/cve-project
- Core service storing and managing vulnerabilities data: https://github.com/dillsh/cve-core
- CVE ingestion service: https://github.com/dillsh/cve-collector
- backend API contracts: https://github.com/dillsh/cve-gRPC
- backend service managing rules etc: https://github.com/dillsh/vulnctl
- Web UI—planning...

---
## Getting Started with Local Development
### 1. Clone all the services
```bash
git clone https://github.com/dillsh/cve-project
git clone https://github.com/dillsh/cve-core
git clone https://github.com/dillsh/cve-collector
git clone https://github.com/dillsh/vulnctl
```

### 2. Put them in one directory
```
workspace/
├── cve-project/
├── cve-core/
└── cve-collector/
└── vulnctl/
```

### 3. Set password for postgres
```bash
cd workspace/cve-project

# create secrets directory
mkdir -p secrets

# create password file
echo "your-secure-password" > secrets/postgres_password.txt
```

### 2. Run docker compose
```bash
docker-compose up -d
```
or use Taskfile.yml to do the same

### 3. Go to the instructions for other services
https://github.com/dillsh/cve-core/blob/main/README.md <br>
https://github.com/dillsh/cve-collector/blob/main/README.md <br>
https://github.com/dillsh/vulnctl/blob/main/README.md

---

