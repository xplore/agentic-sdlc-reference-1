#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check() evals single-quoted conditions on purpose
# Tests gather-breaker-facts.sh against a stubbed `gh` (spec 024 AC7 to AC9). Run from the repo root.
set -uo pipefail

script="$PWD/tools/gates/gather-breaker-facts.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

check "only read-only gh api calls" \
  '! grep -Eq "(-X|--method)[ =]*(POST|PUT|PATCH|DELETE)|(^|[^a-z])gh (pr|issue|workflow|label) |gh api[^|]* (-f|-F|--field|--raw-field|--input)" "${script}"'

# Stub: `gh api <path>` serves ${FX}/<name>.json; a missing file is an API error.
mkdir "${tmp}/bin" "${tmp}/fx"
cat >"${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"${FX}/calls.log"
[[ "$1" == api ]] || { echo "unexpected gh call: $*" >&2; exit 98; }
p="$2"
case "${p}" in
  "repos/o/r/issues?labels=autonomy-paused&state=open&per_page=100") f=open ;;
  "repos/o/r/issues?labels=autonomy-paused&state=closed&per_page=100") f=closed ;;
  "repos/o/r/commits?sha=main&since="*"&per_page=100") f=week ;;
  "repos/o/r/commits?sha=main&per_page=50") f=commits ;;
  repos/o/r/commits/*/check-runs\?per_page=100\&page=1) s="${p#repos/o/r/commits/}"; f="checks-${s%%/*}" ;;
  repos/o/r/commits/*/pulls) s="${p#repos/o/r/commits/}"; f="pulls-${s%%/*}" ;;
  repos/o/r/pulls/*) f="pull-${p##*/}" ;;
  *) echo "unexpected gh path: ${p}" >&2; exit 98 ;;
esac
cat "${FX}/${f}.json" 2>/dev/null || exit 1
STUB
chmod +x "${tmp}/bin/gh"
export FX="${tmp}/fx"
put() { echo "$2" >"${FX}/$1.json"; }
now=$(date -u -d 2026-06-10T12:00:00Z +%s)
run() {
  local modes=("$@")
  ((${#modes[@]} > 0)) || modes=(agent agent agent)
  : >"${FX}/calls.log"
  GATEKEEPER_LOGIN="${GK-bot}" PATH="${tmp}/bin:${PATH}" REQUIRED_CHECKS="CI|Sec" NOW_EPOCH="${now}" \
    bash "${script}" "${REPO-o/r}" "${modes[@]}" 2>/dev/null
}
red='{"check_runs":[{"id":1,"name":"CI","status":"completed","conclusion":"failure"},{"id":2,"name":"Sec","status":"completed","conclusion":"success"}]}'
green='{"check_runs":[{"id":1,"name":"CI","status":"completed","conclusion":"success"},{"id":2,"name":"Sec","status":"completed","conclusion":"success"}]}'
running='{"check_runs":[{"id":1,"name":"CI","status":"in_progress","conclusion":null},{"id":2,"name":"Sec","status":"completed","conclusion":"success"}]}'
commit() { printf '{"sha":"%s","commit":{"message":"%s","committer":{"date":"%s"}}}' "$1" "$2" "$3"; }

reset() {
  rm -f "${FX}"/*
  put open '[{"number":3,"pull_request":{}}]'
  put closed '[{"number":4,"closed_at":"2026-06-01T00:00:00Z"},{"number":5,"closed_at":"2026-06-05T00:00:00Z"},{"number":6,"closed_at":"2026-06-09T00:00:00Z","pull_request":{}}]'
  put commits "[$(commit c1 'fix: x' 2026-06-10T11:00:00Z),$(commit c2 'feat: y' 2026-06-10T10:00:00Z),$(commit c3 'feat: z' 2026-06-10T09:00:00Z)]"
  put week "[$(commit c1 'fix: x' 2026-06-10T11:00:00Z),$(commit r1 'Revert \"feat: a\"' 2026-06-09T10:00:00Z),$(commit r2 'revert(app): b' 2026-06-08T10:00:00Z),$(commit r3 'revert: c\n\nbody' 2026-06-07T10:00:00Z),$(commit n1 'chore: reverting nothing' 2026-06-07T10:00:00Z)]"
  put checks-c1 "${red}"
  put checks-c2 "${red}"
  put checks-c3 "${green}"
  put pulls-c2 '[{"number":9,"merge_commit_sha":"other","merged_at":"2026-06-01T00:00:00Z"},{"number":10,"merge_commit_sha":"c2","merged_at":"2026-06-10T10:00:00Z","labels":[]}]'
  put pull-10 '{"merged_by":{"login":"bot"}}'
}

reset
out=$(run); code=$?
check "output is valid JSON, exit 0, nothing unreadable" '[[ ${code} == 0 && "$(jq -c .unreadable <<<"${out}")" == "[]" ]]'
check "open autonomy-paused issues exclude pull requests (AC9.1)" '[[ "$(jq -r .open_paused <<<"${out}")" == 0 ]]'
check "newest closing of an issue, not a pull request (AC9.2)" '[[ "$(jq -r .last_closed_at <<<"${out}")" == 2026-06-05T00:00:00Z ]]'
check "head is red (AC7)" '[[ "$(jq -r .head_red <<<"${out}")" == true ]]'
check "red run starts at the oldest red commit, before the first green one (AC7)" '[[ "$(jq -r .red_run_oldest.sha <<<"${out}")" == c2 ]]'
check "merged_by the gatekeeper marks it (AC7)" '[[ "$(jq -r .red_run_oldest.gatekeeper <<<"${out}")" == true ]]'
check "the first green commit is not read for its merger" '! grep -q "pulls-c3\|commits/c3/pulls" "${FX}/calls.log"'
check "three reverts found by subject, others ignored (AC8)" '[[ "$(jq -c "[.reverts[].sha]" <<<"${out}")" == "[\"r1\",\"r2\",\"r3\"]" ]]'

put pull-10 '{"merged_by":{"login":"alice"}}'
out=$(run)
check "a person merging is not the gatekeeper (AC7)" '[[ "$(jq -r .red_run_oldest.gatekeeper <<<"${out}")" == false ]]'

put pulls-c2 '[{"number":10,"merge_commit_sha":"c2","merged_at":"2026-06-10T10:00:00Z","labels":[{"name":"gate:auto"}]}]'
rm -f "${FX}/pull-10.json"
out=$(run)
check "the gate:auto label marks it without reading the pull request (AC7)" '[[ "$(jq -r .red_run_oldest.gatekeeper <<<"${out}")" == true && "$(jq -c .unreadable <<<"${out}")" == "[]" ]]'

put pulls-c2 '[]'
out=$(run)
check "a commit with no merged pull request is not a gatekeeper merge (AC7)" '[[ "$(jq -r .red_run_oldest.gatekeeper <<<"${out}")" == false ]]'

reset
put checks-c1 "${green}"
out=$(run)
check "green head: not red, no oldest, no further walk (AC7)" '[[ "$(jq -r .head_red <<<"${out}")" == false && "$(jq -c .red_run_oldest <<<"${out}")" == null ]] && ! grep -q "commits/c2/" "${FX}/calls.log"'

reset
put checks-c1 "${running}"
out=$(run)
check "a running check is not red (AC7)" '[[ "$(jq -r .head_red <<<"${out}")" == false ]]'

reset
put checks-c1 "${red//failure/cancelled}"
out=$(run)
check "a cancelled check is not red (AC7)" '[[ "$(jq -r .head_red <<<"${out}")" == false ]]'

reset
put checks-c2 "${running}"
out=$(run)
check "a running check inside the run does not end it (AC7)" '[[ "$(jq -r .red_run_oldest.sha <<<"${out}")" == c2 ]]'

reset
put commits "[$(commit c1 'fix: x' 2026-06-08T11:00:00Z),$(commit c2 'feat: y' 2026-06-08T10:00:00Z)]"
out=$(run)
check "a red run older than a day stops at the first old commit without reading its merger (AC7)" \
  '[[ "$(jq -r .red_run_oldest.sha <<<"${out}")" == c1 && "$(jq -r .red_run_oldest.gatekeeper <<<"${out}")" == false ]] && ! grep -q "/pulls" "${FX}/calls.log"'

reset
all=""
for i in $(seq 1 50); do
  all+="$(commit "k${i}" 'x' 2026-06-10T11:00:00Z),"
  put "checks-k${i}" "${red}"
done
put commits "[${all%,}]"
out=$(run); code=$?
check "a red run of 50 commits is unreadable, never a guess (AC7)" '[[ ${code} == 0 && "$(jq -r .head_red <<<"${out}")" == null ]] && jq -e ".unreadable | length > 0" <<<"${out}" >/dev/null'

reset
out=$(run human human human); code=$?
check "all modes human reads nothing (AC9.3)" '[[ ${code} == 0 && "$(jq -c . <<<"${out}")" == "{\"skipped\":true,\"unreadable\":[]}" && ! -s "${FX}/calls.log" ]]'

# Unreadable facts are null and named; exit stays 0 (AC9.4).
unreadable_case() { # <name> <fixture to remove>
  local name="$1" fixture="$2"
  reset
  rm -f "${FX}/${fixture}.json"
  out=$(run); code=$?
  check "${name} is named as unreadable, exit 0 (AC9.4)" '[[ ${code} == 0 ]] && jq -e ".unreadable | length > 0" <<<"${out}" >/dev/null'
}
unreadable_case "open issues" open
unreadable_case "closed issues" closed
unreadable_case "week of commits" week
unreadable_case "commits of main" commits
unreadable_case "check runs of the head" checks-c1
unreadable_case "pull request of the oldest red commit" pulls-c2
unreadable_case "merger of the oldest red commit" pull-10

reset
put closed '[{"number":4,"closed_at":null}]'
out=$(run)
check "a closed issue without closed_at is unreadable (AC9.2)" 'jq -e ".unreadable | length > 0" <<<"${out}" >/dev/null'

reset
put open '{"message":"nope"}'
out=$(run)
check "a non-array answer is unreadable, not nothing found (AC9.4)" 'jq -e "(.unreadable | length > 0) and .open_paused == null" <<<"${out}" >/dev/null'

GK="" out=$(run)
check "an empty gatekeeper login is unreadable (AC9.4)" 'jq -e ".unreadable | length > 0" <<<"${out}" >/dev/null'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all gather-breaker-facts cases passed"
