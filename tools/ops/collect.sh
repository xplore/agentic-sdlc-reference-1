#!/usr/bin/env bash
# Collects read-only operational facts into a folder for the ops-investigator agent, so the
# agent itself needs no network access and no secrets.
# Usage: STAGING_URL=... PRODUCTION_URL=... [SENTRY_READ_TOKEN=... SENTRY_ORG=... SENTRY_BASE_URL=...] GH_TOKEN=... \
#        tools/ops/collect.sh <owner/repo> <out-dir>
set -euo pipefail

repo="${1:?owner/repo required}"
out="${2:?output directory required}"
mkdir -p "${out}"

probe() { # name, url, [max seconds]
  local result meta body
  result=$(curl -sS --max-time "${3:-90}" -w '\n%{http_code} %{time_total}' "$2" 2>&1) || true
  meta="${result##*$'\n'}"
  body="${result%$'\n'*}"
  jq -n --arg url "$2" --arg code "${meta% *}" --arg seconds "${meta#* }" --arg body "${body:0:2000}" \
    '{url: $url, http_status: $code, seconds: $seconds, body: $body}' > "${out}/$1.json"
  # In the log too, so the timings can be read without downloading the artifact.
  echo "$1: HTTP ${meta% *} in ${meta#* } s"
}

# A sleeping free-tier service can answer 502 at once, for a minute or more, before it wakes (#171).
# So a gateway error or no answer is tried again for WAKE_SECONDS, and how long it lasted is recorded.
wake() { # name, url
  local start=${SECONDS} limit="${WAKE_SECONDS:-360}" first="" code tries=0 left
  while :; do
    # Never past the limit: a hanging site must leave time in the job to report it.
    left=$((limit - (SECONDS - start)))
    ((left <= 240)) || left=240
    ((left >= 1)) || left=1
    probe "$1" "$2" "${left}"
    tries=$((tries + 1))
    code=$(jq -r .http_status "${out}/$1.json")
    [[ "${code}" =~ ^(502|503|504|000)$ ]] || break
    first="${first:-${code}}"
    sleep "${WAKE_PAUSE:-15}"
    ((SECONDS - start < limit)) || break
  done
  jq --arg first "${first}" --argjson tries "${tries}" --argjson waited "$((SECONDS - start))" \
    '. + {attempts: $tries, first_error: $first, seconds_waited: $waited}' "${out}/$1.json" > "${out}/$1.tmp"
  mv "${out}/$1.tmp" "${out}/$1.json"
  [[ -z "${first}" ]] || echo "$1: first answered ${first}, now ${code} after ${tries} attempts and $((SECONDS - start)) s"
}

probe_environment() { # staging|production
  local env="$1" var="${1^^}_URL" url component
  url="${!var:-}"
  [[ -z "${url}" ]] && return 0
  url="${url%/}"
  # Info first: it touches no dependency, so it wakes a sleeping free-tier instance and a slow
  # cold start isn't mistaken for a hanging health check. Cold starts of about 160 s were seen
  # on #119, hence the long limit; the recorded seconds show how long the wake-up took.
  wake "${env}-info" "${url}/actuator/info"
  probe "${env}-health" "${url}/actuator/health"
  # Each component alone, so a hanging health endpoint names its culprit (#119). 404 = not present.
  for component in db diskSpace ping ssl livenessState readinessState; do
    probe "${env}-health-${component}" "${url}/actuator/health/${component}" 15
  done
}

# In parallel: a hanging environment takes minutes to time out
probe_environment staging &
probe_environment production &
wait

# Recent deploy runs (successes and failures) for context
gh api "repos/${repo}/actions/workflows/deploy.yml/runs?per_page=10" \
  --jq '[.workflow_runs[] | {id, display_title, conclusion, created_at, html_url}]' \
  > "${out}/deploy-runs.json" 2>/dev/null || echo '[]' > "${out}/deploy-runs.json"

# Failed checks on main. A check that isn't required can stay red there for weeks unseen: pull
# requests are judged on their new lines only (#162).
bash "$(dirname "${BASH_SOURCE[0]}")/failed-checks.sh" "${repo}" > "${out}/main-checks.json" \
  || echo '{"error": "the checks of main could not be read"}' > "${out}/main-checks.json"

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
