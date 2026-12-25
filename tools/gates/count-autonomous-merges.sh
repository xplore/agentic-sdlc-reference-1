#!/usr/bin/env bash
# Counts autonomous merges in the last 24 hours (spec 020 AC1, AC2). Read-only: only `gh api` GETs.
# Usage: GATEKEEPER_LOGIN=<app-slug>[bot] GH_TOKEN=... count-autonomous-merges.sh <owner/repo>
# Prints the count. Fails closed (non-zero, nothing on stdout) when the count is not certain.
# A merged PR counts if merged_by is the gatekeeper OR it has the gate:auto label (once per PR).
# COUNT_NOW_EPOCH overrides "now" for tests.
set -euo pipefail

repo="${1:?owner/repo required}"
login="${GATEKEEPER_LOGIN:-}"
[[ -n "${login}" ]] || { echo "GATEKEEPER_LOGIN is empty; cannot count merges" >&2; exit 1; }

max_pages=5
max_details=50
now="${COUNT_NOW_EPOCH:-$(date -u +%s)}"
cutoff=$((now - 86400))
cutoff_iso=$(date -u -d "@${cutoff}" +%Y-%m-%dT%H:%M:%SZ)

declare -A counted=() seen=()
details=0

for ((page = 1; page <= max_pages; page++)); do
  list=$(gh api "repos/${repo}/pulls?state=closed&base=main&sort=updated&direction=desc&per_page=100&page=${page}")
  jq -e 'type == "array"' <<<"${list}" >/dev/null || { echo "unexpected pull list response" >&2; exit 1; }

  # Candidates: merged inside the window. Tab-separated: number, has gate:auto label.
  # Computed into a variable first so that a jq failure aborts (set -e) instead of undercounting.
  candidates=$(jq -r --arg c "${cutoff_iso}" '.[] | select(.merged_at != null and .merged_at >= $c)
    | [.number, ([.labels[]?.name] | index("gate:auto") != null)] | @tsv' <<<"${list}")

  while IFS=$'\t' read -r n auto; do
    [[ -z "${n}" || -n "${seen[${n}]:-}" ]] && continue
    seen[${n}]=1
    if [[ "${auto}" == true ]]; then
      counted[${n}]=1
      continue
    fi
    details=$((details + 1))
    if ((details > max_details)); then
      echo "more than ${max_details} merged PRs in the window; cannot count safely" >&2
      exit 1
    fi
    by=$(gh api "repos/${repo}/pulls/${n}" | jq -er '.merged_by.login // ""') \
      || { echo "cannot read PR #${n}" >&2; exit 1; }
    [[ "${by}" == "${login}" ]] && counted[${n}]=1
  done <<<"${candidates}"

  size=$(jq length <<<"${list}")
  ((size < 100)) && break
  oldest=$(jq -r '[.[].updated_at] | min' <<<"${list}")
  # Full page whose oldest update is before the window: nothing older can have merged inside it.
  [[ "${oldest}" < "${cutoff_iso}" ]] && break
  if ((page == max_pages)); then
    echo "more than ${max_pages} full pages inside the window; cannot count safely" >&2
    exit 1
  fi
done

echo "${#counted[@]}"
