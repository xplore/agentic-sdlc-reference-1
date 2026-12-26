#!/usr/bin/env bash
# Builds the facts JSON for check-merge-policy.sh. Read-only: only `gh api` GET calls.
# Usage: GH_TOKEN=... tools/gates/gather-facts.sh <owner/repo> <pr>
# GATEKEEPER_LOGIN: the gatekeeper app login, needed to count autonomous merges (fails closed if unset).
# REQUIRED_CHECKS: '|'-separated check-run names (default: the CI and Security gates).
set -euo pipefail

repo="${1:?owner/repo required}"
pr="${2:?pr number required}"
required="${REQUIRED_CHECKS:-Build & test (./mvnw verify)|Guardrail hook tests|Secrets (Gitleaks)|SAST (Semgrep)|Dependency CVEs (OSV-Scanner)|Filesystem & IaC (Trivy)}"

get() { gh api "$@"; }

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# Fails closed: if the count is unknown the script exits here and writes no facts.
merges_today=$("${here}/count-autonomous-merges.sh" "${repo}")

pull=$(get "repos/${repo}/pulls/${pr}")
head_sha=$(jq -r .head.sha <<<"${pull}")
files=$(get "repos/${repo}/pulls/${pr}/files?per_page=100" --paginate | jq -s 'add // []')
commits=$(get "repos/${repo}/pulls/${pr}/commits?per_page=100" --paginate | jq -s 'add // []')
checks=$(get "repos/${repo}/commits/${head_sha}/check-runs?per_page=100" | jq '.check_runs // []')
reviews=$(get "repos/${repo}/pulls/${pr}/reviews?per_page=100" --paginate | jq -s 'add // []')

# Linked issue: "Closes/Fixes/Resolves #n" in the PR body, else the number in the branch name.
issue=$(jq -r '((.body // "") | capture("(?i)(closes|fixes|resolves) #(?<n>[0-9]+)").n)
  // (.head.ref | capture("^claude/(?<n>[0-9]+)-").n) // empty' <<<"${pull}" 2>/dev/null || true)

spec_merged=false
if [[ -n "${issue}" ]]; then
  specs=$(get "repos/${repo}/contents/specs?ref=main" | jq -r '.[].name')
  for s in ${specs}; do
    [[ "${s}" == 000-* || "${s}" == README* ]] && continue
    # Not piped into grep -q: it stops at the first match, and pipefail then reports a failure.
    if grep -Eq "#${issue}\b" <<<"$(get "repos/${repo}/contents/specs/${s}?ref=main" --jq .content | base64 -d)"; then
      spec_merged=true
      break
    fi
  done
fi

migrations='[]'
while IFS=$'\t' read -r name raw; do
  [[ -z "${name}" ]] && continue
  body=$(get "${raw}" --jq .content | base64 -d)
  migrations=$(jq --arg b "${body}" '. + [$b]' <<<"${migrations}")
done < <(jq -r '.[] | select(.filename | test("db/migration/.*\\.sql$")) | select(.status != "removed")
  | [.filename, "repos/'"${repo}"'/contents/\(.filename)?ref='"${head_sha}"'"] | @tsv' <<<"${files}")

# Verdict: only a PR *review* by claude[bot] counts. Only the reviewer workflow may post reviews
# (agent-review.yml); any agent can post a plain comment, so a marker in a comment could be
# forged and is ignored. The latest such review wins. Its machine-readable marker
#   <!-- review-verdict: approve|changes|block; blocking: N; sha: <sha> -->
# is parsed first; without one, the emoji applies (anything but ✅ counts as blocking). A malformed
# marker is no verdict. If the latest review was dismissed, there is no verdict: an older
# review never takes its place. The SHA is the commit GitHub records for the review, and a marker naming
# a different commit is no verdict. Only approve with blocking 0 is clean.
review=$(jq '
  def marker: capture("<!--\\s*review-verdict:\\s*(?<v>approve|changes|block);\\s*blocking:\\s*(?<n>[0-9]+);\\s*sha:\\s*(?<s>[0-9A-Za-z]+)\\s*-->"; "");
  [.[] | select(.user.login == "claude[bot]" and .state != "PENDING" and (.body // "") != "")] | sort_by(.submitted_at) | last
  | if . == null or .state == "DISMISSED" then null
    elif (.body | test("review-verdict")) then
      ((.body | [marker] | first) as $m
       | if $m == null or $m.s != .commit_id then null
         else {sha: .commit_id,
               blocking: (if $m.v == "approve" then ($m.n | tonumber)
                          else ([($m.n | tonumber), 1] | max) end)} end)
    else {sha: .commit_id,
          blocking: (if (.body | test("^\\s*(#+\\s*)?✅|Verdict.*✅")) then 0 else 1 end)} end' <<<"${reviews}")

jq -n --argjson pull "${pull}" --argjson files "${files}" --argjson commits "${commits}" \
  --argjson checks "${checks}" --argjson review "${review}" --argjson migrations "${migrations}" \
  --argjson merges "${merges_today}" --arg required "${required}" --arg issue "${issue}" --argjson spec_merged "${spec_merged}" '
  {
    head_sha: $pull.head.sha,
    required_checks: [($required | split("|"))[] as $n
      | ([$checks[] | select(.name == $n)] | last) as $c
      | {name: $n, conclusion: ($c.conclusion // "missing"), sha: ($c.head_sha // "missing")}],
    review: $review,
    linked_issue: (if $issue == "" then null else ($issue | tonumber) end),
    spec_merged: $spec_merged,
    changed_lines: ($pull.additions + $pull.deletions),
    changed_paths: [$files[] | .filename, (.previous_filename // empty)],
    migrations: $migrations,
    labels: [$pull.labels[].name],
    ci_fixer_attempts: ([$commits[] | select(.commit.message | contains("[ci-fix]"))] | length),
    autonomous_merges_today: $merges
  }'
