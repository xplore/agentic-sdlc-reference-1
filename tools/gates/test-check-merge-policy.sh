#!/usr/bin/env bash
# Table test for check-merge-policy.sh (spec 016 AC1-AC4). Run from the repo root.
set -uo pipefail

script="tools/gates/check-merge-policy.sh"
dir="tools/gates/fixtures"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0

pass() { echo "ok   $1"; }
fail() { echo "FAIL $1"; failures=$((failures + 1)); }

# variant <name> <jq filter>: derive a facts file from the passing fixture
variant() { jq "$2" "${dir}/pass.json" >"${tmp}/$1.json"; }

# expect_fail <description> <failing item id> <jq filter>
expect_fail() {
  variant case "$3"
  local out code
  out=$("${script}" "${tmp}/case.json" 2>/dev/null)
  code=$?
  if [[ ${code} == 1 && "$(jq -r .result <<<"${out}")" == escalate &&
    "$(jq -r --arg id "$2" '[.items[] | select(.id == $id and .ok == false and (.detail | length) > 0)] | length' <<<"${out}")" == 1 &&
    "$(jq '[.items[] | select(.ok == false)] | length' <<<"${out}")" == 1 ]]; then
    pass "$1"
  else
    fail "$1 (exit ${code})"
  fi
}

out=$("${script}" "${dir}/pass.json" 2>/dev/null)
code=$?
if [[ ${code} == 0 && "$(jq -r .result <<<"${out}")" == pass && "$(jq '.items | length' <<<"${out}")" == 8 &&
  "$(jq 'all(.items[]; .ok)' <<<"${out}")" == true ]]; then pass "all items hold (AC1)"; else fail "all items hold (AC1)"; fi

expect_fail "red check (AC2)" checks_green '.required_checks[0].conclusion = "failure"'
expect_fail "check on old sha (AC2)" checks_green '.required_checks[0].sha = "old"'
expect_fail "no checks (AC2)" checks_green '.required_checks = []'
expect_fail "no review (AC2)" review_verdict '.review = null'
expect_fail "review for old sha (AC2)" review_verdict '.review.sha = "old"'
expect_fail "review with blocking items (AC2)" review_verdict '.review.blocking = 2'
expect_fail "no linked issue (AC2)" spec_and_size '.linked_issue = null'
expect_fail "no merged spec (AC2)" spec_and_size '.spec_merged = false'
expect_fail "400 changed lines (AC2)" spec_and_size '.changed_lines = 400'
expect_fail "3 ci-fix attempts (AC2)" ci_fixer_attempts '.ci_fixer_attempts = 3'
for l in security needs-human governance; do
  expect_fail "label ${l} (AC2)" blocking_labels ".labels += [\"${l}\"]"
done
for p in .github/workflows/x.yml .claude/settings.json infra/main.tf config/x.xml deploy/smoke-test.sh tools/gates/check-merge-policy.sh CLAUDE.md AGENTS.md .github/CODEOWNERS CODEOWNERS; do
  expect_fail "path ${p} (AC2)" human_owned_paths ".changed_paths += [\"${p}\"]"
done
expect_fail "DROP migration (AC2)" destructive_migration '.migrations += ["ALTER TABLE t DROP COLUMN c;"]'
expect_fail "RENAME migration (AC2)" destructive_migration '.migrations += ["ALTER TABLE t RENAME TO u;"]'
expect_fail "TRUNCATE migration (AC2)" destructive_migration '.migrations += ["TRUNCATE TABLE t;"]'
expect_fail "DELETE FROM migration (AC2)" destructive_migration '.migrations += ["delete from t where id = 1;"]'
expect_fail "ALTER COLUMN TYPE migration (AC2)" destructive_migration '.migrations += ["ALTER TABLE t ALTER COLUMN c TYPE bigint;"]'
expect_fail "5 merges today (AC2, spec 020 AC3)" daily_cap '.autonomous_merges_today = 5'
expect_fail "6 merges today (spec 020 AC3)" daily_cap '.autonomous_merges_today = 6'

variant four '.autonomous_merges_today = 4'
out=$("${script}" "${tmp}/four.json" 2>/dev/null)
if [[ "$(jq -r '.items[] | select(.id == "daily_cap") | .ok' <<<"${out}")" == true ]]; then
  pass "4 merges today keep daily_cap ok (spec 020 AC3)"; else fail "4 merges today keep daily_cap ok (spec 020 AC3)"; fi

variant additive '.migrations = ["CREATE TABLE a (id int);", "ALTER TABLE a ADD COLUMN b int;", "CREATE INDEX i ON a (b);", "ALTER TABLE a ADD COLUMN c text NOT NULL DEFAULT '"'"''"'"';", "CREATE UNIQUE INDEX u ON a (c);"]'
out=$("${script}" "${tmp}/additive.json" 2>/dev/null)
if [[ "$(jq -r '.items[] | select(.id == "destructive_migration") | .ok' <<<"${out}")" == true ]]; then
  pass "additive migration is fine (AC3)"; else fail "additive migration is fine (AC3)"; fi

# AC4: invalid input exits 2, message on stderr, no pass on stdout
check_invalid() {
  local desc="$1" file="$2" out err code
  out=$("${script}" "${file}" 2>"${tmp}/err")
  code=$?
  err=$(<"${tmp}/err")
  if [[ ${code} == 2 && -n "${err}" && "${out}" != *'"pass"'* ]]; then pass "${desc} (AC4)"; else fail "${desc} (AC4, exit ${code})"; fi
}
check_invalid "malformed JSON" "${dir}/malformed.json"
check_invalid "missing review fact" "${dir}/missing-review.json"
check_invalid "missing file" "${tmp}/nope.json"
variant wrongtype '.changed_lines = "12"'
check_invalid "wrong type" "${tmp}/wrongtype.json"
echo '[]' >"${tmp}/array.json"
check_invalid "not an object" "${tmp}/array.json"

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all check-merge-policy cases passed"
