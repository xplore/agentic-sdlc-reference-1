#!/usr/bin/env bash
# Opens the circuit breaker issue (spec 024 AC7 to AC9). Writes only when the decision says trip.
# Usage: GH_TOKEN=... open-breaker-issue.sh <owner/repo> <decision.json>
# Reads the breaker again right before writing, so a second run that raced the first opens nothing.
# Exit: 0 when the issue was opened or nothing was needed. 1 when input or state can't be read.
set -uo pipefail

repo="${1:-}"
decision="${2:-}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

[[ -n "${repo}" ]] || { echo "open-breaker-issue: repo name is empty" >&2; exit 1; }
[[ -n "${decision}" && -r "${decision}" ]] || { echo "open-breaker-issue: decision file is not readable" >&2; exit 1; }

# No -e: it reports `false` as a failure.
trip=$(jq -r 'if type == "object" and (.trip | type) == "boolean" then .trip else error("no trip") end' "${decision}" 2>/dev/null) \
  || { echo "open-breaker-issue: decision is not valid JSON with a trip" >&2; exit 1; }
if [[ "${trip}" == false ]]; then
  echo "open-breaker-issue: no trigger; nothing opened"
  exit 0
fi
[[ "${trip}" == true ]] || { echo "open-breaker-issue: decision is empty" >&2; exit 1; }
reason=$(jq -er 'if (.reason | type) == "string" and .reason != "" then .reason else error("no reason") end' "${decision}" 2>/dev/null) \
  || { echo "open-breaker-issue: decision has no reason" >&2; exit 1; }

state=$(bash "${here}/circuit-breaker.sh" "${repo}") \
  || { echo "open-breaker-issue: cannot read the breaker; nothing opened" >&2; exit 1; }
if [[ "${state}" == open ]]; then
  echo "open-breaker-issue: an autonomy-paused issue is already open; nothing opened"
  exit 0
fi

body="The circuit breaker opened. Every gate is human until a person closes this issue.

Evidence: ${reason}

Closing this issue resumes autonomy. Commits from before the closing never open another one."
gh issue create --repo "${repo}" --title "Autonomy paused: circuit breaker opened" --body "${body}" \
  --label autonomy-paused --label needs-human \
  || { echo "open-breaker-issue: could not create the issue" >&2; exit 1; }
