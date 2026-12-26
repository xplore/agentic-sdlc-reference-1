#!/usr/bin/env bash
# Waits until no required check on the head of main is missing or still running (spec 024 AC3.3).
# Usage: GH_TOKEN=... wait-for-main.sh <owner/repo> <max-seconds>
# Env: REQUIRED_CHECKS ('|'-separated, default in limits.sh), POLL_SECONDS (default 30).
# It only waits: always exits 0, and decide-deploy.sh judges the result.
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=limits.sh disable=SC1091
source "${here}/limits.sh"

repo="${1:-}"
max="${2:-0}"
required="${REQUIRED_CHECKS:-${DEFAULT_REQUIRED_CHECKS}}"
while :; do
  pending=$(bash "${here}/check-runs.sh" "${repo}" main | jq -er --arg r "${required}" '
    . as $c | [$r | split("|")[] | . as $n
      | select(any($c[]; .name == $n and .status == "completed") | not)] | join(", ")' 2>/dev/null) \
    || pending="unreadable"
  [[ -z "${pending}" ]] && { echo "Every required check on main has finished."; exit 0; }
  ((SECONDS >= max)) && { echo "Stopped waiting after ${max} s. Not finished: ${pending}"; exit 0; }
  sleep "${POLL_SECONDS:-30}"
done
