#!/usr/bin/env bash
# Builds the facts JSON for check-spec-policy.sh. Read-only: only `gh api` GET calls.
# Usage: GH_TOKEN=... tools/gates/gather-spec-facts.sh <owner/repo> <pr>
# Reuses gather-facts.sh for checks, review verdict, labels and the linked issue, then adds the
# changed paths and the spec file (printed to stderr-free stdout as JSON field spec_file).
set -euo pipefail

repo="${1:?owner/repo required}"
pr="${2:?pr number required}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

base=$("${here}/gather-facts.sh" "${repo}" "${pr}")
spec_file=$(jq -r '[.changed_paths[] | select(test("^specs/[^/]+\\.md$"))] | first // empty' <<<"${base}")

jq --arg spec "${spec_file}" '
  {head_sha, required_checks, review, linked_issue, changed_paths, labels, autonomous_merges_today,
   spec_file: (if $spec == "" then null else $spec end)}' <<<"${base}"
