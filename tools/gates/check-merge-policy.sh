#!/usr/bin/env bash
# Evaluates the merge preconditions (spec 016) from a facts file. Pure: no network, no writes.
# Usage: check-merge-policy.sh <facts.json>
# Exit: 0 pass, 1 escalate, 2 invalid input. Prints JSON on stdout.
set -uo pipefail
# shellcheck source=limits.sh disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/limits.sh"

facts="${1:-}"
if [[ -z "${facts}" || ! -r "${facts}" ]]; then
  echo "usage: check-merge-policy.sh <facts.json> (file must be readable)" >&2
  exit 2
fi
if ! jq -e . "${facts}" >/dev/null 2>&1; then
  echo "facts file is not valid JSON" >&2
  exit 2
fi

# Every fact must be present with the right type; a missing fact never passes.
if ! problem=$(jq -r '
  def need(k; t): if (has(k) | not) then "missing fact: \(k)"
    elif (.[k] | type) != t then "wrong type for fact: \(k)" else empty end;
  def needn(k; t): if (has(k) | not) then "missing fact: \(k)"
    elif (.[k] != null and (.[k] | type) != t) then "wrong type for fact: \(k)" else empty end;
  if type != "object" then "facts must be a JSON object" else
  [need("head_sha"; "string"), need("required_checks"; "array"), needn("review"; "object"),
   needn("linked_issue"; "number"), need("spec_merged"; "boolean"), need("changed_lines"; "number"),
   need("changed_paths"; "array"), need("migrations"; "array"), need("labels"; "array"),
   need("ci_fixer_attempts"; "number"), need("autonomous_merges_today"; "number")]
  | first // empty end' "${facts}") || [[ -n "${problem}" ]]; then
  echo "invalid facts: ${problem:-unreadable}" >&2
  exit 2
fi

result=$(jq -c --argjson cap "${DAILY_MERGE_CAP}" '
  def item(id; ok; detail): {id: id, ok: ok, detail: detail};
  . as $f
  | [
    ( [$f.required_checks[] | select(.conclusion != "success" or .sha != $f.head_sha)] as $bad
      | item("checks_green"; (($f.required_checks | length) > 0 and ($bad | length) == 0);
          if ($f.required_checks | length) == 0 then "no required checks reported"
          elif ($bad | length) > 0 then "not green on head sha: \($bad | map(.name) | join(", "))"
          else "all required checks green on head sha" end)),
    ( item("review_verdict";
          ($f.review != null and $f.review.sha == $f.head_sha and $f.review.blocking == 0);
          if $f.review == null then "no review verdict"
          elif $f.review.sha != $f.head_sha then "review verdict is for a different sha"
          elif $f.review.blocking != 0 then "review has \($f.review.blocking) blocking item(s)"
          else "review clean on head sha" end)),
    ( item("spec_and_size";
          ($f.linked_issue != null and $f.spec_merged and $f.changed_lines < 400);
          if $f.linked_issue == null then "no linked issue"
          elif ($f.spec_merged | not) then "no merged spec"
          elif $f.changed_lines >= 400 then "\($f.changed_lines) changed lines (limit 399)"
          else "linked issue, merged spec, \($f.changed_lines) changed lines" end)),
    ( item("ci_fixer_attempts"; $f.ci_fixer_attempts < 3; "\($f.ci_fixer_attempts) ci-fix attempt(s)")),
    ( [$f.labels[] | select(. == "security" or . == "needs-human" or . == "governance")] as $l
      | item("blocking_labels"; ($l | length) == 0;
          if ($l | length) > 0 then "blocking label(s): \($l | join(", "))" else "no blocking labels" end)),
    ( [$f.changed_paths[] | select(test("^(\\.github/|\\.claude/|infra/|config/|deploy/|tools/gates/)") or . == "CLAUDE.md" or . == "AGENTS.md" or . == "CODEOWNERS" or test("(^|/)CODEOWNERS$"))] as $p
      | item("human_owned_paths"; ($p | length) == 0;
          if ($p | length) > 0 then "human-owned path(s): \($p | join(", "))" else "no human-owned paths changed" end)),
    ( [$f.migrations[] | select(test("\\b(DROP|RENAME|TRUNCATE)\\b|DELETE\\s+FROM|ALTER\\s+COLUMN\\b[^;]*\\bTYPE\\b"; "i"))] | length) as $d
      | item("destructive_migration"; $d == 0;
          if $d > 0 then "\($d) migration(s) contain DROP, RENAME, TRUNCATE, DELETE FROM or ALTER COLUMN TYPE" else "no destructive migration" end),
    ( item("daily_cap"; $f.autonomous_merges_today < $cap; "\($f.autonomous_merges_today) autonomous merge(s) today (cap \($cap))"))
  ] as $items
  | {result: (if all($items[]; .ok) then "pass" else "escalate" end), head_sha: $f.head_sha, items: $items}' "${facts}") || {
  echo "could not evaluate facts" >&2
  exit 2
}

echo "${result}"
[[ "$(jq -r .result <<<"${result}")" == "pass" ]]
