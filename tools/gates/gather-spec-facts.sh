#!/usr/bin/env bash
# Builds the facts JSON for check-spec-policy.sh. Read-only: only `gh api` GET calls.
# Usage: GH_TOKEN=... tools/gates/gather-spec-facts.sh <owner/repo> <pr>
# Reuses gather-facts.sh for checks, review verdict, labels and the linked issue, then adds the
# changed paths, the spec file (field spec_file) and spec_files: {path, status, previous_filename}
# for every PR file that is, or was renamed from, a path under specs/.
set -euo pipefail

repo="${1:?owner/repo required}"
pr="${2:?pr number required}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

files=$(gh api "repos/${repo}/pulls/${pr}/files?per_page=100" --paginate | jq -s 'add // []')
base=$("${here}/gather-facts.sh" "${repo}" "${pr}")
spec_file=$(jq -r '[.changed_paths[] | select(test("^specs/[^/]+\\.md$"))] | first // empty' <<<"${base}")

jq --arg spec "${spec_file}" --argjson files "${files}" '
  {head_sha, required_checks, review, linked_issue, changed_paths, labels, autonomous_merges_today,
   spec_files: ([$files[] | select(.filename | startswith("specs/"))
     | {path: .filename, status, previous_filename: (.previous_filename // null)}]
     + [$files[] | select((.filename | startswith("specs/") | not) and ((.previous_filename // "") | startswith("specs/")))
     | {path: .filename, status, previous_filename}]),
   spec_file: (if $spec == "" then null else $spec end)}' <<<"${base}"
