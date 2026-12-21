#!/usr/bin/env bash
# Collects read-only operational facts into a folder for the ops-investigator agent, so the
# agent itself needs no network access and no secrets.
# Usage: STAGING_URL=... PRODUCTION_URL=... [SENTRY_READ_TOKEN=... SENTRY_ORG=... SENTRY_BASE_URL=...] GH_TOKEN=... \
#        tools/ops/collect.sh <owner/repo> <out-dir>
set -euo pipefail

repo="${1:?owner/repo required}"
out="${2:?output directory required}"
mkdir -p "${out}"

probe() { # name, url
  local code body
  body=$(curl -sS --max-time 90 -w '\n%{http_code}' "$2" 2>&1) || true
  code="${body##*$'\n'}"
  body="${body%$'\n'*}"
  jq -n --arg url "$2" --arg code "${code}" --arg body "${body:0:2000}" \
    '{url: $url, http_status: $code, body: $body}' > "${out}/$1.json"
}

for env in staging production; do
  var="${env^^}_URL"
  url="${!var:-}"
  [[ -z "${url}" ]] && continue
  url="${url%/}"
  probe "${env}-health" "${url}/actuator/health"
  probe "${env}-info" "${url}/actuator/info"
done

# Recent deploy runs (successes and failures) for context
gh api "repos/${repo}/actions/workflows/deploy.yml/runs?per_page=10" \
  --jq '[.workflow_runs[] | {id, display_title, conclusion, created_at, html_url}]' \
  > "${out}/deploy-runs.json" 2>/dev/null || echo '[]' > "${out}/deploy-runs.json"

# Unresolved Sentry issues from the last 24 hours (optional, read-only token)
if [[ -n "${SENTRY_READ_TOKEN:-}" && -n "${SENTRY_ORG:-}" ]]; then
  curl -fsS --max-time 30 -H "Authorization: Bearer ${SENTRY_READ_TOKEN}" \
    "${SENTRY_BASE_URL:-https://sentry.io/api/}0/projects/${SENTRY_ORG}/taskflow/issues/?query=is:unresolved&statsPeriod=24h" |
    jq '[.[] | {id, shortId, title, culprit, level, count, userCount, firstSeen, lastSeen, permalink,
               environments: (.tags // [] | map(select(.key == "environment")) | .[0].topValues // [] | map(.value))}]' \
    > "${out}/sentry-issues.json" || echo '{"error": "Sentry query failed"}' > "${out}/sentry-issues.json"
else
  echo '{"note": "Sentry not configured (SENTRY_READ_TOKEN or SENTRY_ORGANIZATION missing)"}' > "${out}/sentry-issues.json"
fi

date -u +%Y-%m-%dT%H:%M:%SZ > "${out}/collected-at.txt"
ls "${out}"
