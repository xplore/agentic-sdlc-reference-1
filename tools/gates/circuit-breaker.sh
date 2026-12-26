#!/usr/bin/env bash
# Prints the circuit breaker state (spec 023 AC2): `open` if any open issue has the
# `autonomy-paused` label, else `closed`. Read-only: one `gh api` GET.
# Usage: GH_TOKEN=... circuit-breaker.sh <owner/repo>
# Exits non-zero with nothing on stdout when the state is not certain (AC3).
set -euo pipefail

repo="${1:-}"
[[ -n "${repo}" ]] || { echo "circuit-breaker: repo name is empty" >&2; exit 1; }

per_page=100
resp=$(gh api "repos/${repo}/issues?state=open&labels=autonomy-paused&per_page=${per_page}") \
  || { echo "circuit-breaker: cannot read issues" >&2; exit 1; }
jq -e 'type == "array" and all(.[]; type == "object")' <<<"${resp}" >/dev/null 2>&1 \
  || { echo "circuit-breaker: unexpected response" >&2; exit 1; }

size=$(jq length <<<"${resp}")
# Pull requests share this endpoint; only real issues count.
issues=$(jq '[.[] | select(.pull_request == null)] | length' <<<"${resp}") \
  || { echo "circuit-breaker: cannot parse response" >&2; exit 1; }

if ((issues > 0)); then
  echo open
elif ((size >= per_page)); then
  echo "circuit-breaker: full page of results, may be truncated" >&2
  exit 1
else
  echo closed
fi
