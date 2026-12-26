#!/usr/bin/env bash
# Rollback guard (spec 023 AC6). Prints `skip` if an issue (open or closed) carries the marker
# `<!-- rollback-for: <run id>/<attempt> -->`, else `proceed`. Read-only: one `gh api` GET.
# Usage: GITHUB_REPOSITORY=o/r GH_TOKEN=... rollback-guard.sh <run-id> <attempt>
# If the issues cannot be read it still prints `proceed`: a broken production matters more than a
# duplicate issue. A new attempt has a different marker, so it gets its own rollback.
set -uo pipefail

run_id="${1:-}"
attempt="${2:-}"
repo="${GITHUB_REPOSITORY:-}"
[[ -n "${run_id}" && -n "${attempt}" ]] || { echo "rollback-guard: run id or attempt is empty" >&2; exit 1; }

[[ -n "${repo}" ]] || echo "rollback-guard: GITHUB_REPOSITORY is empty" >&2

marker="<!-- rollback-for: ${run_id}/${attempt} -->"
if resp=$(gh api "repos/${repo}/issues?state=all&labels=incident&per_page=100" 2>/dev/null) \
  && found=$(jq -r --arg m "${marker}" \
    'if type == "array" then any(.[]; .pull_request == null and ((.body // "") | contains($m))) else error("x") end' \
    <<<"${resp}" 2>/dev/null); then
  if [[ "${found}" == true ]]; then
    echo skip
    exit 0
  fi
else
  echo "rollback-guard: cannot read issues, rolling back anyway" >&2
fi
echo proceed
