#!/usr/bin/env bash
# The one write step of the merge gate in agent mode (spec 020 AC4, AC5, AC7, AC8).
# Usage: GH_TOKEN=... GATE_MODE_MERGE=agent GATEKEEPER_LOGIN=... \
#          act-merge.sh <owner/repo> <pr> <head-sha> <decision.json> <policy.json>
# Optional: GATE=merge (default when unset) or spec; the mode variable is GATE_MODE_MERGE or GATE_MODE_SPEC.
# For spec, LINKED_ISSUE (numeric) is required: it gets needs-human on an escalation (spec 017 AC5) and
# agent:implement after a merge (via merge-approved.sh, AC4). Without it the spec gate only escalates.
# decision.json is the output of decide-merge.sh. Writes go only through `gh api` POSTs to
# issues/<pr>/comments and issues/<pr>/labels, and through merge-approved.sh.
# Exit: 0 the decision was carried out (merged, or the escalation/comment was written),
#       1 a write failed, 2 usage, a bad GATE, or the mode variable is not exactly 'agent'.
# Anything unexpected (bad decision JSON, unknown action, failed merge) escalates; nothing else merges.
set -uo pipefail

# Refuse before any other work and before any API call.
gate="${GATE-merge}"
case "${gate}" in
  merge) mode_var=GATE_MODE_MERGE ;;
  spec) mode_var=GATE_MODE_SPEC ;;
  *) echo "act-merge: GATE must be 'merge' or 'spec'; making no changes" >&2; exit 2 ;;
esac
if [[ "${!mode_var:-}" != "agent" ]]; then
  echo "act-merge: ${mode_var} is not exactly 'agent'; making no changes" >&2
  exit 2
fi

repo="${1:?owner/repo required}"
pr="${2:?pr number required}"
sha="${3:?head sha required}"
decision_file="${4:?decision.json required}"
policy_file="${5:?policy.json required}"
[[ "${repo}" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || { echo "act-merge: bad repo" >&2; exit 2; }
[[ "${pr}" =~ ^[0-9]+$ ]] || { echo "act-merge: pr must be a number" >&2; exit 2; }
[[ "${sha}" =~ ^[0-9a-fA-F]{7,40}$ ]] || { echo "act-merge: head sha must be hex" >&2; exit 2; }
linked=""
heading="Gate decision (agent)"
if [[ "${gate}" == "spec" ]]; then
  heading="Gate decision (agent, spec)"
  [[ "${LINKED_ISSUE:-}" =~ ^[0-9]+$ ]] && linked="${LINKED_ISSUE}"
fi
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT

marker="<!-- gate-request-changes -->"
items=$(jq -c '(.items // []) | if type == "array" then . else [] end' "${policy_file}" 2>/dev/null) || items='[]'

# Unusable decision JSON becomes an escalation, never a merge.
action="escalate"
why="the gate decision was malformed"
reasons='[]'
if parsed=$(jq -c 'if type == "object" and (.action | type) == "string" then
      {action, why: (if (.why | type) == "string" then .why else "" end),
       reasons: (if (.reasons | type) == "array" then .reasons else [] end)}
    else empty end' "${decision_file}" 2>/dev/null) && [[ -n "${parsed}" ]]; then
  action=$(jq -r .action <<<"${parsed}")
  why=$(jq -r .why <<<"${parsed}")
  reasons=$(jq -c .reasons <<<"${parsed}")
fi

# The spec gate needs the linked issue to hand over or to flag; without it nothing may merge.
if [[ "${gate}" == "spec" && -z "${linked}" ]]; then
  action="escalate"
  why="the spec PR has no valid linked issue (LINKED_ISSUE)"
fi

# render <kind> prints a comment body. Agent-written text may echo an injected PR: redact credential
# shapes, break @mentions, drop markup and cap the length. Only the literal @claude we add survives.
render() {
  jq -rn --arg kind "$1" --arg sha "${sha}" --arg why "${why}" --arg marker "${marker}" --arg heading "${heading}" \
    --argjson reasons "${reasons}" --argjson items "${items}" '
    def plain: tostring
      | gsub("(sk-ant-|gh[opsur]_|github_pat_)[A-Za-z0-9_-]+"; "REDACTED")
      | gsub("[A-Za-z0-9+/_=-]{40,}"; "REDACTED")
      | gsub("@"; "@​") | gsub("[\\[\\]<>`|]"; "") | gsub("\n"; " ")
      | if length > 300 then .[0:300] + "…" else . end;
    def table: ["| Policy item | OK | Detail |", "|---|---|---|",
      ($items[] | select(type == "object")
        | "| `\(.id | plain)` | \(if .ok == true then "✅" else "❌" end) | \(.detail // "" | plain) |")];
    def line: if type == "object" then "\((.item // "check") | plain): \((.detail // "") | plain)" else plain end;
    def open_reasons: [$reasons[] | select(type != "object" or .ok != true)] | if length > 0 then . else $reasons end;
    if $kind == "request-changes" then
      ([$marker, "@claude the gatekeeper asked for changes on `\($sha[0:7])`: \($why | plain)", ""]
        + [open_reasons[] | "- " + line]) | join("\n")
    elif $kind == "merge" then
      (["### \($heading)", "",
        "**Decision: `merge`** (squash) for head `\($sha)`, because \($why | plain).", ""]
        + table + ["", "Gatekeeper checks:"] + [$reasons[] | "- " + line]) | join("\n")
    else
      (["### \($heading)", "",
        "**Decision: `escalate`** for head `\($sha[0:7])`. No merge was made: \($why | plain).",
        "A person decides next.", ""] + table) | join("\n")
    end'
}

post_comment() { gh api -X POST "repos/${repo}/issues/${pr}/comments" -f "body=$(cat "$1")" >/dev/null; }
add_label() { gh api -X POST "repos/${repo}/issues/${pr}/labels" -f "labels[]=$1" >/dev/null; }
add_issue_label() { gh api -X POST "repos/${repo}/issues/${linked}/labels" -f "labels[]=$1" >/dev/null; }

escalate() { # escalate <why>: needs-human label plus one comment; each write is tried even if the other fails
  why="$1"
  render escalate >"${tmp}/escalate.md"
  local rc=0
  add_label needs-human || { echo "act-merge: adding needs-human failed" >&2; rc=1; }
  if [[ -n "${linked}" ]]; then
    add_issue_label needs-human || { echo "act-merge: adding needs-human to the linked issue failed" >&2; rc=1; }
  fi
  post_comment "${tmp}/escalate.md" || { echo "act-merge: posting the escalation comment failed" >&2; rc=1; }
  echo "Escalated #${pr}: ${why}"
  return "${rc}"
}

case "${action}" in
  merge)
    render merge >"${tmp}/merge.md"
    DECISION_COMMENT_FILE="${tmp}/merge.md" GATE="${gate}" LINKED_ISSUE="${linked}" "${here}/merge-approved.sh" "${repo}" "${pr}" "${sha}"
    code=$?
    case "${code}" in
      0) exit 0 ;;
      3) escalate "the head moved after approval, so GitHub refused the merge" ;;
      4) escalate "daily_cap: the daily limit of autonomous merges is reached" ;;
      *) escalate "the merge failed" ;;
    esac
    exit $?
    ;;
  request-changes)
    render request-changes >"${tmp}/rc.md"
    post_comment "${tmp}/rc.md" || { echo "act-merge: posting the request-changes comment failed" >&2; exit 1; }
    echo "Asked for changes on #${pr}"
    ;;
  escalate)
    escalate "${why:-the gatekeeper escalated}"
    exit $?
    ;;
  *)
    escalate "unknown action"
    exit $?
    ;;
esac
