#!/usr/bin/env bash
# Runs all test suites that are excluded from CI.
# Continues on failure and prints a consolidated summary at the end.
set +e

PASS=0; FAIL=0
SUMMARY=$(mktemp)
G=$(printf '\033[32m'); R=$(printf '\033[31m')
Y=$(printf '\033[33m'); N=$(printf '\033[0m')

colorize() {
  printf '%s' "$1" | sed -E \
    -e "s/([0-9]+)( passed)/${G}\1\2${N}/g" \
    -e "s/([0-9]+)( skipped)/${Y}\1\2${N}/g" \
    -e "s/([0-9]+)( (failed|error))/${R}\1\2${N}/g"
}

run_suite() {
  local label="$1"
  echo ""
  echo "---- $label ----------------------------------------"
  local tmp; tmp=$(mktemp)
  task "$label" 2>&1 | tee "$tmp"
  local ec=${PIPESTATUS[0]}
  local detail
  detail=$(grep -oE '[0-9]+ (passed|failed).*in [0-9]+[.,][0-9]+s' "$tmp" 2>/dev/null | tail -1 || true)
  rm -f "$tmp"
  local colored_detail
  colored_detail=$(colorize "$detail")
  if [ "$ec" -eq 0 ]; then
    printf "${G}  PASS${N}  %-22s%s\n" "$label" "${colored_detail:+(${colored_detail})}" >> "$SUMMARY"
    PASS=$((PASS + 1))
  else
    printf "${R}  FAIL${N}  %-22s%s\n" "$label" "${colored_detail:+(${colored_detail})}" >> "$SUMMARY"
    FAIL=$((FAIL + 1))
  fi
}

# workflow tests
run_suite collector:wt
# integration tests
run_suite collector:it
# contract tests
run_suite collector:ct
# notification tests
run_suite collector:nt
# end-to-end tests
run_suite collector:e2e
# integration tests
run_suite core:it
# scenario tests
run_suite core:st
# end-to-end tests
run_suite core:e2e
# integration tests
run_suite maintenance:it
# contract tests
run_suite maintenance:ct
# workflow tests
run_suite maintenance:wt
# notification tests
run_suite maintenance:nt

echo ""
echo "========================================================"
echo "  Pre-release test summary"
echo "========================================================"
cat "$SUMMARY"
echo "--------------------------------------------------------"
if [ "$FAIL" -eq 0 ]; then FCOLOR="$G"; else FCOLOR="$R"; fi
printf "  Passed: ${G}%d${N}   Failed: ${FCOLOR}%d${N}\n" "$PASS" "$FAIL"
printf "  note: %sskipped%s = network unreachable or rate-limited\n" "$Y" "$N"
echo "========================================================"
rm -f "$SUMMARY"

[ "$FAIL" -eq 0 ]
