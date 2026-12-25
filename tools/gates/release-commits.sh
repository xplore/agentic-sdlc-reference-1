#!/usr/bin/env bash
# Lists commit subjects since the latest release (spec 020 AC9). Read-only: only `gh api` GETs.
# Usage: GH_TOKEN=... release-commits.sh <owner/repo> <head-sha>
# Prints a JSON array of first lines of the commit messages between the latest non-draft `v*` release
# tag and <head-sha>. Fails closed (non-zero, nothing on stdout) when there is no tag, the API fails,
# the compare status is not "ahead", or the commit list is truncated.
set -uo pipefail

repo="${1:?owner/repo required}"
sha="${2:?head sha required}"
[[ "${sha}" =~ ^[0-9a-fA-F]{7,40}$ ]] || { echo "head sha must be hex" >&2; exit 2; }

releases=$(gh api "repos/${repo}/releases?per_page=100") || { echo "cannot read the releases" >&2; exit 1; }
tag=$(jq -er '[.[] | select(.draft == false and (.tag_name | type) == "string" and (.tag_name | startswith("v")))][0].tag_name' \
  <<<"${releases}" 2>/dev/null) || { echo "no v* release tag found" >&2; exit 1; }
# The tag goes into a URL path: accept only plain tag characters.
[[ "${tag}" =~ ^v[A-Za-z0-9._-]+$ ]] || { echo "unusable release tag" >&2; exit 1; }

cmp=$(gh api "repos/${repo}/compare/${tag}...${sha}?per_page=100") || { echo "cannot compare ${tag}...${sha}" >&2; exit 1; }
jq -e '.status == "ahead"' <<<"${cmp}" >/dev/null 2>&1 || { echo "compare status is not 'ahead'" >&2; exit 1; }
# GitHub caps the commit list; fewer commits than total_commits means we would miss some.
jq -e '(.commits | type) == "array" and (.total_commits | type) == "number" and .total_commits <= (.commits | length)' \
  <<<"${cmp}" >/dev/null 2>&1 || { echo "commit list is truncated or malformed" >&2; exit 1; }

jq -ce '[.commits[].commit.message | split("\n")[0]]' <<<"${cmp}" || { echo "malformed commits" >&2; exit 1; }
