#!/usr/bin/env bash
# Picks the rollback target (spec 023 AC4, AC5): the newest production deployment whose version is
# not the failed one and whose status history contains `success`. Read-only: `gh api` GETs only.
# Usage: GITHUB_REPOSITORY=o/r GH_TOKEN=... pick-rollback-target.sh <failed-version>
# Prints the version (the deployment description, exactly vX.Y.Z), or nothing when there is none.
# Exits non-zero when the API cannot be read; the job treats that as no target.
set -euo pipefail

failed="${1:-}"
repo="${GITHUB_REPOSITORY:-}"
[[ -n "${failed}" ]] || { echo "pick-rollback-target: failed version is empty" >&2; exit 1; }
[[ -n "${repo}" ]] || { echo "pick-rollback-target: repo name is empty" >&2; exit 1; }

deployments=$(gh api "repos/${repo}/deployments?environment=production&per_page=100") \
  || { echo "pick-rollback-target: cannot read deployments" >&2; exit 1; }
# Newest first; only exact vX.Y.Z descriptions are candidates ($ would allow a trailing newline). GitHub's own deployments for the
# job's `environment:` have other descriptions and are ignored here.
candidates=$(jq -r --arg failed "${failed}" '
  if type == "array" then
    .[] | select((.description // "") | test("\\Av[0-9]+\\.[0-9]+\\.[0-9]+\\z"))
        | select(.description != $failed) | "\(.id) \(.description)"
  else error("not an array") end' <<<"${deployments}") \
  || { echo "pick-rollback-target: unexpected deployments response" >&2; exit 1; }

while read -r id version; do
  [[ -n "${id}" ]] || continue
  statuses=$(gh api "repos/${repo}/deployments/${id}/statuses?per_page=100") \
    || { echo "pick-rollback-target: cannot read statuses of ${id}" >&2; exit 1; }
  # A later `inactive` is normal for every older deployment, so only look for any `success`.
  has_success=$(jq 'if type == "array" then any(.[]; .state == "success") else error("not an array") end' \
    <<<"${statuses}") \
    || { echo "pick-rollback-target: unexpected statuses response" >&2; exit 1; }
  if [[ "${has_success}" == true ]]; then
    echo "${version}"
    exit 0
  fi
done <<<"${candidates}"
