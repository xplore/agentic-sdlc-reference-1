#!/usr/bin/env bash
# Checks a deploy request before the environment approval is requested (#91). Read-only.
# Env: TARGET_ENV, VERSION, ACTOR, PROD_APPROVERS, GITHUB_REPOSITORY, GH_TOKEN.
# The deploy job repeats these checks after the approval; this only makes them fail earlier.
set -euo pipefail

fail() {
  echo "::error::$*"
  exit 1
}

[[ "${TARGET_ENV:-}" =~ ^(staging|production)$ ]] || fail "Unknown environment ${TARGET_ENV:-}"
[[ "${VERSION:-}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] ||
  fail "Version must look like v1.2.3 (got '${VERSION:-}'). Did you mean v${VERSION:-}?"

if [[ "${TARGET_ENV}" == production ]]; then
  ok=false
  IFS=',' read -ra approvers <<<"${PROD_APPROVERS:-}"
  for a in "${approvers[@]}"; do [[ "${a// /}" == "${ACTOR:-}" ]] && ok=true; done
  [[ "${ok}" == true ]] || fail "${ACTOR:-} is not in PROD_APPROVERS; production deploys need an approver."
fi

sha=$(gh api "repos/${GITHUB_REPOSITORY}/commits/${VERSION}" --jq .sha 2>/dev/null) ||
  fail "No release tag ${VERSION}"

if [[ "${TARGET_ENV}" == production ]]; then
  passed=false
  for id in $(gh api "repos/${GITHUB_REPOSITORY}/deployments?environment=staging&sha=${sha}" --jq '.[].id'); do
    if [[ $(gh api "repos/${GITHUB_REPOSITORY}/deployments/${id}/statuses?per_page=100" \
      --jq 'any(.[]; .state == "success")') == true ]]; then passed=true; break; fi
  done
  [[ "${passed}" == true ]] || fail "${VERSION} has no successful staging deployment."
fi

echo "${VERSION} to ${TARGET_ENV}: request is valid."
