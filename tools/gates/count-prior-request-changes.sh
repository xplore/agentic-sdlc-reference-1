#!/usr/bin/env bash
# Counts the gatekeeper's earlier request-changes comments on a PR (spec 020 AC7). Read-only: only `gh api` GETs.
# Usage: GATEKEEPER_LOGIN=<app-slug>[bot] GH_TOKEN=... count-prior-request-changes.sh <owner/repo> <pr>
# Prints the count. A comment counts only if its body STARTS with the marker and its author is the
# gatekeeper login. Fails closed (non-zero, nothing on stdout) on an empty login, an API error or bad JSON.
set -uo pipefail

repo="${1:?owner/repo required}"
pr="${2:?pr number required}"
login="${GATEKEEPER_LOGIN:-}"
[[ -n "${login}" ]] || { echo "GATEKEEPER_LOGIN is empty; cannot count comments" >&2; exit 1; }
[[ "${pr}" =~ ^[0-9]+$ ]] || { echo "pr must be a number" >&2; exit 2; }

marker="<!-- gate-request-changes -->"
per_page=100
max_pages=30
total=0

for ((page = 1; page <= max_pages; page++)); do
  list=$(gh api "repos/${repo}/issues/${pr}/comments?per_page=${per_page}&page=${page}") \
    || { echo "cannot read the comments of #${pr}" >&2; exit 1; }
  jq -e 'type == "array"' <<<"${list}" >/dev/null 2>&1 || { echo "unexpected comments response" >&2; exit 1; }
  n=$(jq -er --arg m "${marker}" --arg l "${login}" '
    [.[] | select(type == "object" and .user.login == $l and (.body | type) == "string" and (.body | startswith($m)))] | length' \
    <<<"${list}") || { echo "malformed comments JSON" >&2; exit 1; }
  total=$((total + n))
  size=$(jq length <<<"${list}") || exit 1
  if ((size < per_page)); then
    echo "${total}"
    exit 0
  fi
done

# Never guess a count: a PR with this many comments goes to a human.
echo "more than ${max_pages} pages of comments; cannot count safely" >&2
exit 1
