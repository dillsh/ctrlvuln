#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

fail() {
  printf 'Deploy aborted: %s\n' "$*" >&2
  exit 1
}

[[ -f .env ]] || fail "Copy .env.sample to .env and configure the full stack."
[[ -f deploy/demo.images.env ]] || fail "Missing release file deploy/demo.images.env."

for secret in postgres_password api_key_admin ai_1_api_key grafana_admin_password; do
  [[ -s "secrets/$secret.txt" ]] || fail "Fill in secrets/$secret.txt."
done

for secret in ai_2_api_key.txt ai_3_api_key.txt nvd_api_key.txt github_token.txt \
  google_oauth_client_secret google_oauth_refresh_token; do
  [[ -f "secrets/$secret" ]] || fail "Create secrets/$secret for the Compose secret mount."
done

volume=cve-project_cvelistv5_data
docker volume inspect "$volume" >/dev/null ||
  fail "Prepare the CVE List volume $volume using the Full Stack instructions."

# Compose gives the shell environment precedence over env files.
unset CVE_CORE_IMAGE CVE_COLLECTOR_IMAGE CVE_MAINTENANCE_IMAGE CVE_NOTIFICATIONS_IMAGE
compose=(docker compose --env-file .env --env-file deploy/demo.images.env
  -f docker-compose.yaml -f compose.images.yaml)

images="$("${compose[@]}" config --images)"
for service in cve-core cve-collector cve-maintenance cve-notifications; do
  grep -Eq "^ghcr\.io/dillsh/$service@sha256:[0-9a-f]{64}$" <<< "$images" ||
    fail "Pin $service to a full GHCR digest in deploy/demo.images.env."
done

"${compose[@]}" pull
"${compose[@]}" up -d --no-build --pull never
"${compose[@]}" ps
