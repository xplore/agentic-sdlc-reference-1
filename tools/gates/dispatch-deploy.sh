#!/usr/bin/env bash
# Starts the production deploy for the gatekeeper (spec 024 AC6). Starts nothing unless the
# decision file says exactly `dispatch` and the version is exactly vX.Y.Z.
# Usage: GITHUB_REPOSITORY=o/r GH_TOKEN=<gatekeeper app token> dispatch-deploy.sh <version> <decision.json>
# Exit: 0 when dispatched, or when the action is record, human or none (reasons are printed).
#       1 when the input is invalid or GitHub refuses the dispatch.
set -uo pipefail

version="${1:-}"
decision="${2:-}"
repo="${GITHUB_REPOSITORY:-}"

[[ -n "${repo}" ]] || { echo "dispatch-deploy: repo name is empty" >&2; exit 1; }
[[ -n "${decision}" && -r "${decision}" ]] || { echo "dispatch-deploy: decision file is not readable" >&2; exit 1; }

# \z (not $) so a trailing newline is not accepted.
jq -en --arg v "${version}" '$v | test("\\Av[0-9]+\\.[0-9]+\\.[0-9]+\\z")' >/dev/null 2>&1 \
  || { echo "dispatch-deploy: version is not exactly vX.Y.Z" >&2; exit 1; }

action=$(jq -er 'if type == "object" and (.action | type) == "string" then .action else error("no action") end' "${decision}" 2>/dev/null) \
  || { echo "dispatch-deploy: decision file is not valid JSON with an action" >&2; exit 1; }

if [[ "${action}" != dispatch ]]; then
  echo "dispatch-deploy: action is ${action}; nothing started"
  jq -r '(.reasons // []) | if type == "array" then .[] | tostring else empty end' "${decision}" 2>/dev/null || true
  exit 0
fi

if ! err=$(gh api -X POST "repos/${repo}/actions/workflows/deploy.yml/dispatches" \
  -f ref=main -f "inputs[environment]=production" -f "inputs[version]=${version}" 2>&1); then
  echo "dispatch-deploy: GitHub refused to start deploy.yml for ${version}." >&2
  echo "dispatch-deploy: the gatekeeper app needs the repository permission 'actions: write'." >&2
  echo "${err}" >&2
  exit 1
fi
echo "dispatch-deploy: started deploy.yml for ${version} in production"
