#!/bin/bash
set -e

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" -d postgres <<-EOSQL
    CREATE DATABASE cve_user;
    CREATE DATABASE vulnerabilities;
EOSQL