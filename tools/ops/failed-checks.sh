#!/usr/bin/env bash
# Prints the checks whose newest finished result on main is a failure: [{name, conclusion, sha}, ...].
# Usage: GH_TOKEN=... failed-checks.sh <owner/repo>
# Looks at the last 5 commits, because the newest one may still be running. Read-only.
# Exits non-zero, printing nothing, when anything can't be read.
set -uo pipefail
repo="${1:-}"
[[ -n "${repo}" ]] || { echo "failed-checks: repo is empty" >&2; exit 1; }
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
shas=$(gh api "repos/${repo}/commits?sha=main&per_page=5" 2>/dev/null | jq -er 'if type == "array" and length > 0 then .[].sha else error("no commits") end' 2>/dev/null) || exit 1
all=""
for sha in ${shas}; do
  runs=$(bash "${here}/../gates/check-runs.sh" "${repo}" "${sha}") || exit 1
  # Skipped and cancelled say nothing about the code, so an older result counts instead.
  all+=$(jq -c --arg sha "${sha}" '[.[] | select(.status == "completed" and (.conclusion | IN("skipped", "cancelled", "neutral") | not))
    | {name, conclusion, sha: $sha}]' <<<"${runs}") || exit 1
done
# Newest commit first, so the first entry of a name is its newest result.
jq -cs 'add | reduce .[] as $c ({}; if has($c.name) then . else .[$c.name] = $c end)
  | [.[] | select(.conclusion != "success")]' <<<"${all}"
