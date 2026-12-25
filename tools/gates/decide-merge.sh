#!/usr/bin/env bash
# Maps the merge policy result plus the gatekeeper answer to one action (spec 020 AC6, AC7, AC9).
# Usage: decide-merge.sh <policy.json> <head-sha> [gatekeeper-exec-file]
# Env: BRANCH (PR head branch), PRIOR_REQUEST_CHANGES (count of earlier request-changes comments,
#      default 0), RELEASE_COMMITS (file: JSON array of commit subjects since the last release),
#      REQUIRED_CHECKS (comma-separated gatekeeper checks that must all be ok to approve; unset means
#      spec_match,tests_real,security,review_findings; set but empty or malformed escalates).
# Prints {"action": "merge"|"request-changes"|"escalate", "why": "...", "reasons": [...]}.
# Pure: no network, no writes. Anything unusable becomes escalate; a policy failure never
# needs the gatekeeper answer at all.
set -uo pipefail

policy="${1:?policy.json required}"
sha="${2:?head sha required}"
exec_file="${3:-}"
prior="${PRIOR_REQUEST_CHANGES:-0}"
[[ "${prior}" =~ ^[0-9]+$ ]] || prior=99

out() { jq -nc --arg a "$1" --arg w "$2" --argjson r "${3:-[]}" '{action: $a, why: $w, reasons: $r}'; }

# Unset means the merge gate default; a set value must be a non-empty list of snake_case names.
required="${REQUIRED_CHECKS-spec_match,tests_real,security,review_findings}"
if [[ ! "${required}" =~ ^[a-z][a-z0-9_]*(,[a-z][a-z0-9_]*)*$ ]]; then
  out escalate "REQUIRED_CHECKS is empty or malformed, so nothing is merged"
  exit 0
fi
needed_json=$(jq -nc --arg s "${required}" '$s | split(",")') || { out escalate "REQUIRED_CHECKS could not be read"; exit 0; }

# The policy result must be for the very commit being merged; a pass for an older commit is stale.
if ! jq -e --arg sha "${sha}" '.result == "pass" and .head_sha == $sha' "${policy}" >/dev/null 2>&1; then
  out escalate "the merge policy did not pass for this commit, so nothing is merged"
  exit 0
fi

[[ -n "${exec_file}" && -s "${exec_file}" ]] || { out escalate "the gatekeeper gave no answer"; exit 0; }

decision=$(jq -c --arg sha "${sha}" --argjson needed "${needed_json}" '
  ([.[] | select(.type == "result") | .result] | last // "")
  | sub("^\\s*```(json)?\\s*"; "") | sub("\\s*```\\s*$"; "")
  | (try fromjson catch null) as $d
  | if $d == null or ($d | type) != "object" then {decision: "escalate", why: "the gatekeeper answer was not valid JSON"}
    elif ($d.decision | IN("approve", "request-changes", "escalate")) | not then {decision: "escalate", why: "unknown decision"}
    elif $d.head_sha != $sha then {decision: "escalate", why: "the gatekeeper reviewed another commit"}
    elif ($d.reasons | type) != "array" or ($d.reasons | all(type == "object") | not) then {decision: "escalate", why: "the gatekeeper reasons were malformed"}
    elif $d.decision == "approve" and ($needed | all(. as $n | any($d.reasons[]; .item == $n and .ok == true)) | not)
      then {decision: "escalate", why: "approve without every check passing"}
    else $d end' "${exec_file}" 2>/dev/null) || { out escalate "the gatekeeper transcript could not be read"; exit 0; }

kind=$(jq -r .decision <<<"${decision}")
reasons=$(jq -c '.reasons // []' <<<"${decision}")
case "${kind}" in
  approve)
    if [[ "${BRANCH:-}" == release-please--* ]]; then
      if ! jq -e 'type == "array" and any(.[]; type == "string" and test("^(feat|fix)(\\([^)]*\\))?!?:"))' \
        "${RELEASE_COMMITS:-/nonexistent}" >/dev/null 2>&1; then
        out escalate "release PR without a feat or fix commit since the last release"
        exit 0
      fi
    fi
    out merge "the policy passed and the gatekeeper approved ${sha:0:7}" "${reasons}"
    ;;
  request-changes)
    if ((prior >= 2)); then
      out escalate "the gatekeeper asked for changes ${prior} time(s) already" "${reasons}"
    else
      out request-changes "$(jq -r '.why // "the gatekeeper asked for changes"' <<<"${decision}")" "${reasons}"
    fi
    ;;
  *) out escalate "$(jq -r '.why // "the gatekeeper escalated"' <<<"${decision}")" "${reasons}" ;;
esac
