#!/usr/bin/env bash
# Read-only smoke test of a running TaskFlow: safe against production (it writes nothing).
# Usage: deploy/smoke-test.sh <base-url> [expected-version]
set -euo pipefail

base_url="${1:?base url required}"
base_url="${base_url%/}"
expected_version="${2:-}"
# Render's free tier sleeps idle services; the first request can take about a minute.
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
  actual=$(curl -fsS --max-time 10 "${base_url}/actuator/info" | jq -r '.build.version')
  [[ "${actual}" == "${expected_version}" ]] || fail "expected version ${expected_version}, got ${actual}"
  echo "  version ${actual} OK"
fi

curl -fsS --max-time 10 "${base_url}/api/tasks" | jq -e 'type == "array"' >/dev/null ||
  fail "GET /api/tasks did not return a JSON array"
echo "  GET /api/tasks OK"

page=$(curl -fsS --max-time 10 "${base_url}/") || fail "UI request failed"
grep -q '<title>TaskFlow</title>' <<<"${page}" || fail "UI did not load"
echo "  UI OK"
echo "Smoke test passed for ${base_url}"
