#!/usr/bin/env bash
# shellcheck disable=SC2016  # backticks in sed patterns are literal
# Table test for check-spec-policy.sh (spec 017 AC1-AC3). Run from the repo root.
set -uo pipefail

script="tools/gates/check-spec-policy.sh"
dir="tools/gates/fixtures/spec"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

# check_item <description> <failing id> <spec file> <facts file>: exactly that item fails
check_item() {
  local out code
  out=$("${script}" "$3" "$4" 2>/dev/null)
  code=$?
  if [[ ${code} == 1 && "$(jq -r .result <<<"${out}")" == escalate &&
    "$(jq -r --arg id "$2" '[.items[] | select(.id == $id and .ok == false and (.detail | length) > 0)] | length' <<<"${out}")" == 1 &&
    "$(jq '[.items[] | select(.ok == false)] | length' <<<"${out}")" == 1 ]]; then
    pass "$1"
  else
    fail "$1 (exit ${code})"
  fi
}
# bad_fact <description> <id> <jq filter>
bad_fact() { jq "$3" "${dir}/facts.json" >"${tmp}/f.json"; check_item "$1" "$2" "${dir}/pass.md" "${tmp}/f.json"; }
# bad_spec <description> <id> <sed expression>
bad_spec() { sed -E "$3" "${dir}/pass.md" >"${tmp}/s.md"; check_item "$1" "$2" "${tmp}/s.md" "${dir}/facts.json"; }

out=$("${script}" "${dir}/pass.md" "${dir}/facts.json" 2>/dev/null)
code=$?
if [[ ${code} == 0 && "$(jq -r .result <<<"${out}")" == pass && "$(jq '.items | length' <<<"${out}")" == 11 &&
  "$(jq 'all(.items[]; .ok)' <<<"${out}")" == true ]]; then pass "all items hold (AC1)"; else fail "all items hold (AC1)"; fi

bad_fact "path outside specs/ (AC2)" spec_only '.changed_paths += ["app/Foo.java"]'
bad_fact "no changed paths (AC2)" spec_only '.changed_paths = []'
for st in modified removed; do
  bad_fact "spec ${st} (AC2)" spec_only ".spec_files[0].status = \"${st}\""
done
bad_fact "spec renamed (AC2)" spec_only '.spec_files[0] |= (.status = "renamed" | .previous_filename = "specs/012-x.md")'
bad_fact "no spec file reported (AC2)" spec_only '.spec_files = []'
jq '.spec_files[0].status = "modified" | .spec_files[0].path = "specs/012-x.md"' "${dir}/facts.json" >"${tmp}/r.json"
out=$("${script}" "${dir}/pass.md" "${tmp}/r.json" 2>/dev/null)
if [[ "$(jq -r '.items[] | select(.id == "spec_only") | .detail' <<<"${out}")" == "changes an approved spec: specs/012-x.md" ]]; then
  pass "reason names the amended spec (AC2)"; else fail "reason names the amended spec (AC2)"; fi
for s in Problem "Acceptance criteria" Design "Out of scope" Risks; do
  bad_spec "missing section ${s} (AC2)" template_sections "s/^## ${s}/## Renamed/"
done
# Without a Test plan heading the rows are gone too, so other items fail as well.
sed -E "s/^## Test plan/## Renamed/" "${dir}/pass.md" >"${tmp}/s.md"
out=$("${script}" "${tmp}/s.md" "${dir}/facts.json" 2>/dev/null)
if [[ "$(jq -r '[.items[] | select(.id == "template_sections" and .ok == false)] | length' <<<"${out}")" == 1 ]]; then
  pass "missing section Test plan (AC2)"; else fail "missing section Test plan (AC2)"; fi
bad_spec "AC not Given/When/Then (AC2)" criteria_testable 's/^(- \*\*AC2\*\*: ).*/\1It works./'
bad_spec "AC without When (AC2)" criteria_testable 's/^(- \*\*AC2\*\*: ).*/\1Given a bad task, then a 400 is returned./'
bad_spec "AC with Then before When (AC2)" criteria_testable 's/^(- \*\*AC2\*\*: ).*/\1Given a bad task, then a 400 is returned when it is saved./'
bad_spec "AC without test plan row (AC2)" tests_mapped 's/^\| AC1 .*//'
bad_spec "test location not a test (AC2)" tests_will_run 's/`TaskServiceTest`/`TaskService`/'
bad_spec "Java test location with other suffix (AC2)" tests_will_run 's/`TaskServiceTest`/`TaskServiceSpec`/'
for m in TBD TODO OPEN:; do
  bad_spec "marker ${m} (AC2)" no_open_markers "s/^None\./${m} later./"
done
bad_fact "no linked issue (AC2)" issue_linked '.linked_issue = null'
bad_fact "red check (AC2)" checks_green '.required_checks[0].conclusion = "failure"'
bad_fact "missing checks (AC2)" checks_green '.required_checks = []'
bad_fact "no review (AC2)" review_verdict '.review = null'
bad_fact "review for old sha (AC2)" review_verdict '.review.sha = "old"'
bad_fact "review with blocking items (AC2)" review_verdict '.review.blocking = 1'
for l in security needs-human governance; do
  bad_fact "label ${l} (AC2)" blocking_labels ".labels += [\"${l}\"]"
done
bad_fact "5 merges today (AC2)" daily_cap '.autonomous_merges_today = 5'

# AC3: invalid input exits 2, message on stderr, no pass on stdout
check_invalid() {
  local desc="$1" s="$2" f="$3" out err code
  out=$("${script}" "${s}" "${f}" 2>"${tmp}/err")
  code=$?
  err=$(<"${tmp}/err")
  if [[ ${code} == 2 && -n "${err}" && "${out}" != *'"pass"'* ]]; then pass "${desc} (AC3)"; else fail "${desc} (AC3, exit ${code})"; fi
}
check_invalid "malformed JSON" "${dir}/pass.md" "${dir}/malformed.json"
check_invalid "unreadable spec" "${tmp}/nope.md" "${dir}/facts.json"
check_invalid "missing facts file" "${dir}/pass.md" "${tmp}/nope.json"
jq 'del(.review)' "${dir}/facts.json" >"${tmp}/m.json"
check_invalid "missing fact" "${dir}/pass.md" "${tmp}/m.json"
jq '.autonomous_merges_today = "0"' "${dir}/facts.json" >"${tmp}/t.json"
jq 'del(.spec_files)' "${dir}/facts.json" >"${tmp}/n.json"
check_invalid "missing spec_files fact" "${dir}/pass.md" "${tmp}/n.json"
check_invalid "wrong type" "${dir}/pass.md" "${tmp}/t.json"
: >"${tmp}/empty.md"
check_invalid "empty spec" "${tmp}/empty.md" "${dir}/facts.json"

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all check-spec-policy cases passed"
