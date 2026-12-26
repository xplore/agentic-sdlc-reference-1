#!/usr/bin/env bash
# Prints the newest run of every check on a commit: [{name, status, conclusion}, ...].
# Usage: GH_TOKEN=... check-runs.sh <owner/repo> <ref>
# Reads every page: jobs of workflow_run, issue and comment events, even skipped ones, all attach to
# the head of main, so it passes 100 within minutes. Exits non-zero, printing nothing, when the
# list can't be read completely.
set -uo pipefail
repo="${1:-}"
ref="${2:-}"
[[ -n "${repo}" && -n "${ref}" ]] || { echo "check-runs: repo or ref is empty" >&2; exit 1; }
pages=""
for page in $(seq 1 20); do
  out=$(gh api "repos/${repo}/commits/${ref}/check-runs?per_page=100&page=${page}" 2>/dev/null) || exit 1
  # Kept on stdin, not in an argument: a full page is larger than one argument may be.
  pages+=$(jq -ce 'if (.check_runs | type) == "array" then .check_runs | map({id, name, status, conclusion})
    else error("not check runs") end' <<<"${out}" 2>/dev/null) || exit 1
  # The last page is the first one that isn't full. A list that never ends is not read completely.
  if jq -e '.check_runs | length < 100' <<<"${out}" >/dev/null; then
    jq -cs 'add | [group_by(.name)[] | sort_by(.id) | last | {name, status, conclusion}]' <<<"${pages}"
    exit
  fi
done
exit 1
