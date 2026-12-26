#!/usr/bin/env bash
# Read-only smoke test of a running TaskFlow: safe against production (it writes nothing).
# Usage: deploy/smoke-test.sh <base-url> [expected-version]
set -euo pipefail

base_url="${1:?base url required}"
base_url="${base_url%/}"
expected_version="${2:-}"
# Render's free tier sleeps idle services; the first request takes about 3 minutes (measured on #119).
attempts="${SMOKE_ATTEMPTS:-30}"

fail() {
  echo "SMOKE FAIL: $*" >&2
  exit 1
}

echo "Waiting for ${base_url} to become ready..."
for ((i = 1; i <= attempts; i++)); do
  health=$(curl -fsS --max-time 10 "${base_url}/actuator/health/readiness" 2>/dev/null || true)
  if grep -q '"UP"' <<<"${health}"; then
    echo "  ready after ${i} attempt(s)"
    break
  fi
  ((i == attempts)) && fail "readiness probe never reported UP"
  sleep 10
done

if [[ -n "${expected_version}" ]]; then
  # Render reports a deploy "live" when the new instance passes its health check, but the old
  # instance can answer for a few more seconds while traffic switches over. Wait for the
  # expected version; any other version after the wait is still a failure.
  version_attempts="${SMOKE_VERSION_ATTEMPTS:-18}"
  for ((i = 1; i <= version_attempts; i++)); do
    actual=$(curl -fsS --max-time 10 "${base_url}/actuator/info" 2>/dev/null | jq -r '.build.version' 2>/dev/null || true)
    [[ "${actual}" == "${expected_version}" ]] && break
    ((i == version_attempts)) && fail "expected version ${expected_version}, got ${actual:-no answer}"
    echo "  version ${actual:-unknown}, waiting for ${expected_version}..."
    sleep 10
  done
  echo "  version ${actual} OK"
fi

# Spec 009 (#20): the full health endpoint must answer, and say UP, within 10 s. Render and the
# readiness check above don't cover it, which is how a hanging /actuator/health went unnoticed.
full_health=$(curl -sS --max-time 10 "${base_url}/actuator/health" 2>/dev/null || true)
jq -e '.status == "UP"' >/dev/null 2>&1 <<<"${full_health}" || fail "/actuator/health not UP within 10 s: ${full_health:-no answer}"
echo "  full health UP"

curl -fsS --max-time 10 "${base_url}/api/tasks" | jq -e 'type == "array"' >/dev/null ||
  fail "GET /api/tasks did not return a JSON array"
echo "  GET /api/tasks OK"

page=$(curl -fsS --max-time 10 "${base_url}/") || fail "UI request failed"
grep -q '<title>TaskFlow</title>' <<<"${page}" || fail "UI did not load"
echo "  UI OK"
echo "Smoke test passed for ${base_url}"
