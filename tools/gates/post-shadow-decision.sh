#!/usr/bin/env bash
# Posts or updates the single "Gate decision (shadow)" comment on a pull request (spec 016 AC7).
# Inputs (env): PR, HEAD_SHA, CODE (check-merge-policy exit code), EXEC_FILE (gatekeeper agent
# transcript, empty when the agent was not asked), policy.json in the working directory, and
# REQUIRED_REASONS (comma-separated checks an approve must pass; defaults to the merge gate's) and
# GATE_NAME (merge or spec, for the wording; defaults to merge).
# DRY_RUN=1 prints the comment instead of posting it. Its only write is that one PR comment.
set -euo pipefail

marker="<!-- gate-decision-shadow -->"

# The decision: the policy escalates on its own; otherwise the agent's JSON, validated.
# Anything unusable (no output, bad JSON, unknown decision, another head SHA) becomes escalate.
agent_decision() {
  [[ -n "${EXEC_FILE:-}" && -s "${EXEC_FILE}" ]] || { echo '{"decision":"escalate","why":"the gatekeeper gave no answer"}'; return; }
  jq -c --arg sha "${HEAD_SHA}" --arg needed_csv "${REQUIRED_REASONS:-spec_match,tests_real,security,review_findings}" '
    ([.[] | select(.type == "result") | .result] | last // "")
    | sub("^\\s*```(json)?\\s*"; "") | sub("\\s*```\\s*$"; "")
    | (try fromjson catch null) as $d
    | ($needed_csv | split(",")) as $needed
    | if $d == null then {decision: "escalate", why: "the gatekeeper answer was not valid JSON"}
      elif ($d | type) != "object" then {decision: "escalate", why: "the gatekeeper answer was not a JSON object"}
      elif ($d.decision | IN("approve", "request-changes", "escalate")) | not then {decision: "escalate", why: "unknown decision"}
      elif $d.head_sha != $sha then {decision: "escalate", why: "the gatekeeper reviewed another commit"}
      elif ($d.reasons | type) != "array" then {decision: "escalate", why: "the gatekeeper reasons were malformed"}
      elif ($d.reasons | all(type == "object")) | not then {decision: "escalate", why: "the gatekeeper reasons were malformed"}
      elif $d.decision == "approve" and ($needed | all(. as $n | any($d.reasons[]; .item == $n and .ok == true)) | not)
        then {decision: "escalate", why: "approve without every check passing"}
      else $d end' "${EXEC_FILE}"
}

case "${CODE:-}" in
  0) decision=$(agent_decision) || decision='{"decision":"escalate","why":"the gatekeeper transcript could not be read"}' ;;
  1) decision=$(jq -nc --arg g "${GATE_NAME:-merge}" '{decision: "escalate", why: "the \($g) policy failed, so the gatekeeper was not asked"}') ;;
  *) decision=$(jq -nc --arg g "${GATE_NAME:-merge}" '{decision: "escalate", why: "the \($g) policy could not be evaluated (bad or missing facts)"}') ;;
esac

# Agent-written text may echo an injected PR: break @mentions and render it as plain text.
body=$(jq -rn --argjson d "${decision}" --slurpfile p <(cat policy.json 2>/dev/null || echo '{"items":[]}') \
  --arg sha "${HEAD_SHA}" --arg marker "${marker}" '
  # Also redact anything shaped like a credential and cap the length: the agent could read files.
  def plain: tostring
    | gsub("(sk-ant-|gh[opsur]_|github_pat_)[A-Za-z0-9_-]+"; "REDACTED")
    | gsub("[A-Za-z0-9+/_=-]{40,}"; "REDACTED")
    | gsub("@"; "@\u200b") | gsub("[\\[\\]<>`|]"; "") | gsub("\n"; " ")
    | if length > 300 then .[0:300] + "…" else . end;
  ($p[0].items // []) as $items
  | [ $marker,
      "### Gate decision (shadow)",
      "",
      "Shadow mode: this records what the gatekeeper **would** decide. A person still decides and merges.",
      "",
      "**Decision: `\($d.decision)`** for head `\($sha[0:7])`" + (if $d.why then ", because \($d.why | plain)." else "" end),
      "",
      "| Policy item | OK | Detail |", "|---|---|---|",
      ($items[] | "| `\(.id)` | \(if .ok then "✅" else "❌" end) | \(.detail | plain) |"),
      (if ($d.reasons // []) | length > 0 then
        ("", "| Gatekeeper check | OK | Detail |", "|---|---|---|",
         ($d.reasons[] | "| \(.item | plain) | \(if .ok == true then "✅" else "❌" end) | \(.detail | plain) |"))
       else empty end),
      (if ($d.requested_changes | type) == "array" and ($d.requested_changes | length) > 0 then
        ("", "Changes it would ask for:", ($d.requested_changes[] | "- \(. | plain)")) else empty end)
    ] | join("\n")')

if [[ "${DRY_RUN:-}" == 1 ]]; then
  printf '%s\n' "${body}"
  exit 0
fi

existing=$(gh api "repos/${GITHUB_REPOSITORY}/issues/${PR}/comments?per_page=100" --paginate \
  | jq -rs --arg m "${marker}" 'add // [] | [.[] | select(.user.login == "github-actions[bot]" and (.body | startswith($m)))][0].id // empty')
if [[ -n "${existing}" ]]; then
  gh api -X PATCH "repos/${GITHUB_REPOSITORY}/issues/comments/${existing}" -f body="${body}" >/dev/null
else
  gh api -X POST "repos/${GITHUB_REPOSITORY}/issues/${PR}/comments" -f body="${body}" >/dev/null
fi
echo "Shadow decision: $(jq -r .decision <<<"${decision}")"
