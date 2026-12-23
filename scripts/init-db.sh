#!/bin/bash
set -eu

backup_dir=/backups
backup_file="$backup_dir/vulnerabilities.sql"

echo "init-db: creating cve_user and vulnerabilities databases"
if ! psql --no-psqlrc --set=ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname postgres <<'SQL'
CREATE DATABASE cve_user;
CREATE DATABASE vulnerabilities;
SQL
then
    echo "init-db: database creation failed" >&2
    exit 1
fi

if [[ -d "$backup_dir" && ! -x "$backup_dir" ]]; then
    echo "init-db: cannot access $backup_dir" >&2
    exit 1
fi

if [[ -e "$backup_file" ]]; then
    if [[ ! -f "$backup_file" || ! -r "$backup_file" || ! -s "$backup_file" ]]; then
        echo "init-db: backup must be a readable, non-empty file at $backup_file" >&2
        exit 1
    fi

    echo "init-db: restoring vulnerabilities from $backup_file"
    if ! psql --no-psqlrc --set=ON_ERROR_STOP=1 --single-transaction \
        --username "$POSTGRES_USER" --dbname vulnerabilities --file "$backup_file"; then
        echo "init-db: restore failed" >&2
        exit 1
    fi
    echo "init-db: restore completed successfully"
else
    echo "init-db: no backup found at $backup_file; skipping restore"
fi

echo "init-db: initialization completed successfully"
