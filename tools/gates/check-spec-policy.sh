#!/usr/bin/env bash
# shellcheck disable=SC2016  # backticks in sed patterns are literal
# Evaluates the spec-gate preconditions (spec 017) from a spec file and a facts file.
# Pure: no network, no writes. Usage: check-spec-policy.sh <spec.md> <facts.json>
# Exit: 0 pass, 1 escalate, 2 invalid input. Prints JSON on stdout.
set -uo pipefail
# shellcheck source=limits.sh disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/limits.sh"

spec="${1:-}"
facts="${2:-}"
if [[ -z "${spec}" || -z "${facts}" || ! -r "${spec}" || ! -r "${facts}" ]]; then
  echo "usage: check-spec-policy.sh <spec.md> <facts.json> (both files must be readable)" >&2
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
   needn("linked_issue"; "number"), need("changed_paths"; "array"), need("labels"; "array"),
   need("autonomous_merges_today"; "number"), need("spec_files"; "array"),
   (if (.spec_files | type) == "array" and ([.spec_files[] | select(type != "object" or (.path | type) != "string" or (.status | type) != "string")] | length) > 0
    then "wrong type for fact: spec_files entries" else empty end)]
  | first // empty end' "${facts}") || [[ -n "${problem}" ]]; then
  echo "invalid facts: ${problem:-unreadable}" >&2
  exit 2
fi

text=$(<"${spec}") || { echo "cannot read spec" >&2; exit 2; }
[[ -n "${text//[[:space:]]/}" ]] || { echo "spec is empty" >&2; exit 2; }

# --- spec text items: each prints "ok|detail" ---
sections_item() {
  local missing=() s
  for s in "Problem" "Acceptance criteria" "Design" "Test plan" "Out of scope" "Risks"; do
    grep -Eq "^## ${s}" <<<"${text}" || missing+=("${s}")
  done
  if ((${#missing[@]} > 0)); then echo "false|missing section(s): $(IFS=,; echo "${missing[*]}")"; else echo "true|all template sections present"; fi
}

ac_lines=$(grep -E '^- \*\*AC[0-9]+\*\*:' <<<"${text}" || true)

criteria_item() {
  local bad=() line id
  [[ -n "${ac_lines}" ]] || { echo "false|no acceptance criteria found"; return; }
  while IFS= read -r line; do
    id=$(grep -Eo '^- \*\*AC[0-9]+' <<<"${line}" | grep -Eo 'AC[0-9]+')
    grep -Eqi 'given .*when .*then ' <<<"${line}" || bad+=("${id}")
  done <<<"${ac_lines}"
  if ((${#bad[@]} > 0)); then echo "false|not in Given/When/Then form: $(IFS=,; echo "${bad[*]}")"; else echo "true|every criterion has Given, When and Then"; fi
}

plan_rows=$(awk '/^## /{p = ($0 ~ /^## Test plan/)} p && /^\|/' <<<"${text}" | grep -E '^\| *AC[0-9]' || true)

covered_ids() {
  local row first i
  while IFS= read -r row; do
    first=$(cut -d'|' -f2 <<<"${row}")
    if [[ "${first}" =~ AC([0-9]+)[[:space:]]+to[[:space:]]+AC([0-9]+) ]]; then
      for ((i = BASH_REMATCH[1]; i <= BASH_REMATCH[2]; i++)); do echo "AC${i}"; done
    fi
    grep -Eo 'AC[0-9]+' <<<"${first}" || true
  done <<<"${plan_rows}"
}

mapped_item() {
  local covered missing=() id
  covered=$(covered_ids | sort -u)
  [[ -n "${ac_lines}" ]] || { echo "false|no acceptance criteria found"; return; }
  while IFS= read -r id; do
    grep -qx "${id}" <<<"${covered}" || missing+=("${id}")
  done < <(grep -Eo '^- \*\*AC[0-9]+' <<<"${ac_lines}" | grep -Eo 'AC[0-9]+')
  if ((${#missing[@]} > 0)); then echo "false|no test plan row for: $(IFS=,; echo "${missing[*]}")"; else echo "true|every criterion has a test plan row"; fi
}

valid_location() {
  [[ "$1" =~ (^|/)[A-Za-z0-9_]+(IntegrationTest|Test)(\.java)?(#[A-Za-z0-9_]+)?$ ]] && return 0
  [[ "$1" =~ ^[A-Za-z0-9_./-]+\.test\.tsx?$ ]] && return 0
  [[ "$1" =~ ^(e2e/|.*/e2e/)[A-Za-z0-9_./-]+$ ]] && return 0
  [[ "$1" =~ ^tools/([A-Za-z0-9_.-]+/)*test-[A-Za-z0-9_.-]+\.sh$ ]] && return 0
  return 1
}

tests_item() {
  local bad=() n=0 row where tok
  while IFS= read -r row; do
    [[ -n "${row}" ]] || continue
    where=$(cut -d'|' -f4- <<<"${row}")
    while IFS= read -r tok; do
      [[ -n "${tok}" ]] || continue
      tok="${tok//\`/}"
      n=$((n + 1))
      valid_location "${tok}" || bad+=("${tok}")
    done < <(grep -Eo '`[^`]+`' <<<"${where}" || true)
  done <<<"${plan_rows}"
  if ((${#bad[@]} > 0)); then echo "false|unrecognised test location(s): $(IFS=,; echo "${bad[*]}")"
  elif ((n == 0)); then echo "false|no test location named"
  else echo "true|${n} test location(s) have a recognised shape"; fi
}

markers_item() {
  # Text in backticks may quote the markers; only bare ones count.
  local stripped hits
  stripped=$(sed -E 's/`[^`]*`//g' <<<"${text}")
  hits=$(grep -Eo 'TBD|TODO|OPEN:' <<<"${stripped}" | sort -u | paste -sd, - || true)
  if [[ -n "${hits}" ]]; then echo "false|open marker(s): ${hits}"; else echo "true|no open markers"; fi
}

items=$(jq -n --argjson cap "${DAILY_MERGE_CAP}" \
  --arg sections "$(sections_item)" --arg criteria "$(criteria_item)" --arg mapped "$(mapped_item)" \
  --arg tests "$(tests_item)" --arg markers "$(markers_item)" --slurpfile f "${facts}" '
  def item(id; s): (s | split("|")) as $p | {id: id, ok: ($p[0] == "true"), detail: ($p[1:] | join("|"))};
  def fact(id; ok; detail): {id: id, ok: ok, detail: detail};
  $f[0] as $f
  | [
    ( [$f.changed_paths[] | select(test("^specs/[^/]+\\.md$") | not)] as $o
      # Only new spec files may pass: amending an approved spec is a human decision.
      | [$f.spec_files[] | select(.status != "added") | (.previous_filename // .path)] as $amended
      | fact("spec_only"; ($f.changed_paths | length) > 0 and ($o | length) == 0
            and ($f.spec_files | length) > 0 and ($amended | length) == 0;
          if ($f.changed_paths | length) == 0 then "no changed paths reported"
          elif ($o | length) > 0 then "path(s) outside specs/: \($o | join(", "))"
          elif ($amended | length) > 0 then "changes an approved spec: \($amended | join(", "))"
          elif ($f.spec_files | length) == 0 then "no spec file reported"
          else "only new spec files added" end)),
    item("template_sections"; $sections),
    item("criteria_testable"; $criteria),
    item("tests_mapped"; $mapped),
    item("tests_will_run"; $tests),
    item("no_open_markers"; $markers),
    fact("issue_linked"; $f.linked_issue != null;
      if $f.linked_issue == null then "no linked issue" else "linked issue #\($f.linked_issue)" end),
    ( [$f.required_checks[] | select(.conclusion != "success" or .sha != $f.head_sha)] as $bad
      | fact("checks_green"; ($f.required_checks | length) > 0 and ($bad | length) == 0;
          if ($f.required_checks | length) == 0 then "no required checks reported"
          elif ($bad | length) > 0 then "not green on head sha: \($bad | map(.name) | join(", "))"
          else "all required checks green on head sha" end)),
    fact("review_verdict"; $f.review != null and $f.review.sha == $f.head_sha and $f.review.blocking == 0;
      if $f.review == null then "no review verdict"
      elif $f.review.sha != $f.head_sha then "review verdict is for a different sha"
      elif $f.review.blocking != 0 then "review has \($f.review.blocking) blocking item(s)"
      else "review clean on head sha" end),
    ( [$f.labels[] | select(. == "security" or . == "needs-human" or . == "governance")] as $l
      | fact("blocking_labels"; ($l | length) == 0;
          if ($l | length) > 0 then "blocking label(s): \($l | join(", "))" else "no blocking labels" end)),
    fact("daily_cap"; $f.autonomous_merges_today < $cap; "\($f.autonomous_merges_today) autonomous merge(s) today (cap \($cap))")
  ] as $items
  | {result: (if all($items[]; .ok) then "pass" else "escalate" end), head_sha: $f.head_sha, items: $items}') || {
  echo "could not evaluate facts" >&2
  exit 2
}

echo "${items}"
[[ "$(jq -r .result <<<"${items}")" == "pass" ]]
