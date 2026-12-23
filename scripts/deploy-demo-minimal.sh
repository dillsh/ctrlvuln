#!/usr/bin/env bash
set -euo pipefail

cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."

fail() {
  printf 'Deploy aborted: %s\n' "$*" >&2
  exit 1
}

[[ -f .env.quickstart ]] || fail "Copy .env.quickstart.sample to .env.quickstart."
[[ -f deploy/demo.images.env ]] || fail "Missing release file deploy/demo.images.env."

for secret in postgres_password api_key_admin ai_1_api_key; do
  [[ -s "secrets/quickstart/$secret.txt" ]] ||
    fail "Fill in secrets/quickstart/$secret.txt."
done

for token in nvd_api_key github_token; do
  [[ -f "secrets/quickstart/$token.txt" ]] ||
    fail "Create secrets/quickstart/$token.txt. It may be empty."
done

volume=ctrlvuln-quickstart_cvelistv5_data
docker volume inspect "$volume" >/dev/null ||
  fail "Prepare the CVE List volume $volume using the quickstart."

# Compose gives the shell environment precedence over env files.
unset CVE_CORE_IMAGE CVE_COLLECTOR_IMAGE CVE_MAINTENANCE_IMAGE
compose=(docker compose --env-file .env.quickstart --env-file deploy/demo.images.env
  -f compose.quickstart.yaml -f compose.images.minimal.yaml)

images="$("${compose[@]}" config --images)"
for service in cve-core cve-collector cve-maintenance; do
  grep -Eq "^ghcr\.io/dillsh/$service@sha256:[0-9a-f]{64}$" <<< "$images" ||
    fail "Pin $service to a full GHCR digest in deploy/demo.images.env."
done

"${compose[@]}" pull
"${compose[@]}" up -d --no-build --pull never
"${compose[@]}" ps
