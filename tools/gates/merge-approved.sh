#!/usr/bin/env bash
# The only write step of the merge gate in agent mode (spec 020 AC4, AC5, AC8, AC13).
# Usage: GH_TOKEN=... GATE_MODE_MERGE=agent GATEKEEPER_LOGIN=... merge-approved.sh <owner/repo> <pr> <approved-sha>
# Optional: DECISION_COMMENT_FILE (posted as the "Gate decision (agent)" comment after the merge).
# GATE: merge (default when unset) or spec. Anything else is exit 2 with no API call. The mode variable
# is GATE_MODE_MERGE for merge and GATE_MODE_SPEC for spec. For spec, LINKED_ISSUE (numeric) is
# required and gets the agent:implement label after the merge (spec 017 AC4).
# Exit: 0 merged, 1 failure, 2 usage or mode not agent, 3 head moved (409), 4 daily cap reached,
#       5 spec gate without a numeric LINKED_ISSUE (nothing is merged).
set -uo pipefail

repo="${1:?owner/repo required}"
pr="${2:?pr number required}"
sha="${3:?approved sha required}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=limits.sh disable=SC1091
source "${here}/limits.sh"

gate="${GATE-merge}"
case "${gate}" in
  merge) mode_var=GATE_MODE_MERGE ;;
  spec) mode_var=GATE_MODE_SPEC ;;
  *) echo "merge-approved: GATE must be 'merge' or 'spec'; refusing to merge" >&2; exit 2 ;;
esac
if [[ "${!mode_var:-}" != "agent" ]]; then
  echo "merge-approved: ${mode_var} is not exactly 'agent'; refusing to merge" >&2
  exit 2
fi
if [[ "${gate}" == "spec" && ! "${LINKED_ISSUE:-}" =~ ^[0-9]+$ ]]; then
  echo "merge-approved: LINKED_ISSUE must be a number for the spec gate; refusing to merge" >&2
  exit 5
fi

# Recount right before merging: act jobs are serialized, so this sees the previous merge.
count=$("${here}/count-autonomous-merges.sh" "${repo}") || { echo "merge-approved: autonomous merges unknown" >&2; exit 1; }
if [[ ! "${count}" =~ ^[0-9]+$ ]] || ((count >= DAILY_MERGE_CAP)); then
  echo "merge-approved: daily_cap reached (${count})" >&2
  exit 4
fi

if ! resp=$(gh api -X PUT "repos/${repo}/pulls/${pr}/merge" -f merge_method=squash -f "sha=${sha}" 2>&1); then
  if grep -q "HTTP 409" <<<"${resp}"; then
    echo "merge-approved: head moved since ${sha}; GitHub rejected the merge (409)" >&2
    exit 3
  fi
  echo "merge-approved: merge failed: ${resp}" >&2
  exit 1
fi

# The merge stands even if the follow-ups fail.
note() { echo "$1" >&2; [[ -n "${GITHUB_STEP_SUMMARY:-}" ]] && echo "$1" >>"${GITHUB_STEP_SUMMARY}"; return 0; }
gh api -X POST "repos/${repo}/issues/${pr}/labels" -f "labels[]=gate:auto" >/dev/null 2>&1 \
  || note "Merged #${pr}, but adding the gate:auto label failed."
if [[ "${gate}" == "spec" ]]; then
  gh api -X POST "repos/${repo}/issues/${LINKED_ISSUE}/labels" -f "labels[]=agent:implement" >/dev/null 2>&1 \
    || note "Merged #${pr}, but adding the agent:implement label to #${LINKED_ISSUE} failed."
fi
if [[ -n "${DECISION_COMMENT_FILE:-}" ]]; then
  gh api -X POST "repos/${repo}/issues/${pr}/comments" -f "body=$(cat "${DECISION_COMMENT_FILE}")" >/dev/null 2>&1 \
    || note "Merged #${pr}, but posting the decision comment failed."
fi
echo "Merged #${pr} at ${sha}"
exit 0
