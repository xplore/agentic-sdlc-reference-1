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
if [[ ! "${VERSION:-}" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
  hint=""
  [[ "${VERSION:-}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] && hint=" Did you mean v${VERSION}?"
  fail "Version must look like v1.2.3 (got '${VERSION:-}').${hint}"
fi

if [[ "${TARGET_ENV}" == production ]]; then
  ok=false
  IFS=',' read -ra approvers <<<"${PROD_APPROVERS:-}"
  for a in "${approvers[@]}"; do [[ "${a// /}" == "${ACTOR:-}" ]] && ok=true; done
  [[ "${ok}" == true ]] || fail "${ACTOR:-} is not in PROD_APPROVERS; production deploys need an approver."
fi

# Tags only: commits/<ref> would also resolve a branch of the same name. An annotated tag
# points at a tag object, so peel it to its commit.
ref=$(gh api "repos/${GITHUB_REPOSITORY}/git/ref/tags/${VERSION}" --jq '"\(.object.type) \(.object.sha)"' 2>/dev/null) ||
  fail "No release tag ${VERSION}"
read -r kind sha <<<"${ref}"
if [[ "${kind}" == tag ]]; then
  sha=$(gh api "repos/${GITHUB_REPOSITORY}/git/tags/${sha}" --jq .object.sha) || fail "Cannot read tag ${VERSION}"
fi

if [[ "${TARGET_ENV}" == production ]]; then
  passed=false
  for id in $(gh api "repos/${GITHUB_REPOSITORY}/deployments?environment=staging&sha=${sha}" --jq '.[].id'); do
    if [[ $(gh api "repos/${GITHUB_REPOSITORY}/deployments/${id}/statuses?per_page=100" \
      --jq 'any(.[]; .state == "success")') == true ]]; then passed=true; break; fi
  done
  [[ "${passed}" == true ]] || fail "${VERSION} has no successful staging deployment."
fi

echo "${VERSION} to ${TARGET_ENV}: request is valid."
