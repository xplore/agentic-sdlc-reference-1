#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check() evals single-quoted conditions on purpose
# Tests merge-approved.sh against a stubbed `gh` (spec 020 AC4, AC5, AC8, AC13). Run from the repo root.
set -uo pipefail
script="$PWD/tools/gates/merge-approved.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

mkdir "${tmp}/bin"
cat >"${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"${GH_LOG}"
case "$*" in
  "api repos/o/r/pulls?state=closed"*) cat "${GH_MERGED}" ;;
  "api repos/o/r/pulls/"[0-9]) echo '{"merged_by":{"login":"someone"}}' ;;
  *"-X PUT repos/o/r/pulls/5/merge"*)
    if [[ -n "${MERGE_FAIL:-}" ]]; then echo "gh: Head branch was modified (HTTP ${MERGE_FAIL})" >&2; exit 1; fi
    if [[ -n "${MERGE_FAIL_TEXT:-}" ]]; then echo "${MERGE_FAIL_TEXT}" >&2; exit 1; fi
    echo '{"merged":true}' ;;
  *"/labels"*) [[ -n "${LABEL_FAIL:-}" ]] && exit 1; echo '[]' ;;
  *"/comments"*) [[ -n "${COMMENT_FAIL:-}" ]] && exit 1; echo '{}' ;;
  *) echo "unexpected gh call: $*" >&2; exit 98 ;;
esac
STUB
chmod +x "${tmp}/bin/gh"
export PATH="${tmp}/bin:${PATH}" GH_LOG="${tmp}/log" GH_MERGED="${tmp}/merged.json" GATEKEEPER_LOGIN="gk[bot]"
now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
autos() { jq -nc --arg n "${now}" --argjson k "$1" '[range($k) | {number: (. + 1), merged_at: $n, updated_at: $n, labels: [{name: "gate:auto"}]}]'; }
autos 0 >"${GH_MERGED}"
echo "comment body" >"${tmp}/comment.md"
merges() { grep -c -- "-X PUT" "${GH_LOG}"; }
run() { : >"${GH_LOG}"; GATE_MODE_MERGE="${TEST_MODE-agent}" DECISION_COMMENT_FILE="${tmp}/comment.md" GITHUB_STEP_SUMMARY="${tmp}/summary" "${script}" o/r 5 abc1234 2>"${tmp}/err"; }

run; code=$?
check "merges when mode is agent (AC4)" '[[ ${code} == 0 && "$(merges)" == 1 ]]'
check "merge call is squash and carries the approved sha (AC4, AC5)" 'grep -q -- "-X PUT repos/o/r/pulls/5/merge -f merge_method=squash -f sha=abc1234" "${GH_LOG}"'
check "comment body comes from DECISION_COMMENT_FILE" 'grep -q -- "/comments -f body=comment body" "${GH_LOG}"'
: >"${GH_LOG}"; GATE_MODE_MERGE=agent env -u DECISION_COMMENT_FILE GITHUB_STEP_SUMMARY="${tmp}/summary" "${script}" o/r 5 abc1234 2>/dev/null; code=$?
check "no comment is posted when DECISION_COMMENT_FILE is unset" '[[ ${code} == 0 && "$(merges)" == 1 ]] && ! grep -q "/comments" "${GH_LOG}"'
run
check "adds gate:auto and posts one comment (AC4)" '[[ "$(grep -c "/labels.*gate:auto" "${GH_LOG}")" == 1 && "$(grep -c "/comments" "${GH_LOG}")" == 1 ]]'

for m in human shadow AGENT true ""; do
  TEST_MODE="${m}" run; code=$?
  check "mode '${m}' never calls gh (AC8)" '[[ ${code} != 0 && ! -s "${GH_LOG}" ]]'
done
( unset GATE_MODE_MERGE; : >"${GH_LOG}"; "${script}" o/r 5 abc1234 2>/dev/null ); code=$?
check "unset mode never calls gh (AC8)" '[[ ${code} != 0 && ! -s "${GH_LOG}" ]]'

MERGE_FAIL=409 run; code=$?
check "409 is a distinct non-zero exit and nothing else is written (AC5)" '[[ ${code} == 3 && "$(wc -l <"${GH_LOG}")" == "$(grep -c "pulls" "${GH_LOG}")" ]] && ! grep -q "/labels\|/comments" "${GH_LOG}"'
MERGE_FAIL_TEXT="gh: Server Error for sha 409abc4 (HTTP 500)" run; code=$?
check "409 inside other error text is a plain failure, exit 1" '[[ ${code} == 1 ]] && ! grep -q "/labels\|/comments" "${GH_LOG}"'
MERGE_FAIL=500 run; code=$?
check "other merge failure exits 1 with no label or comment" '[[ ${code} == 1 ]] && ! grep -q "/labels\|/comments" "${GH_LOG}"'

: >"${tmp}/summary"
LABEL_FAIL=1 run; code=$?
check "label failure after merge: logged, comment still posted, exit zero (AC4)" '[[ ${code} == 0 && "$(merges)" == 1 ]] && grep -q "label failed" "${tmp}/summary" && ! grep -q "comment failed" "${tmp}/summary" && grep -q "/comments" "${GH_LOG}"'
: >"${tmp}/summary"
COMMENT_FAIL=1 run; code=$?
check "comment failure after merge: logged, label still added, exit zero (AC4)" '[[ ${code} == 0 && "$(merges)" == 1 ]] && grep -q "comment failed" "${tmp}/summary" && ! grep -q "label failed" "${tmp}/summary" && grep -q "/labels" "${GH_LOG}"'

# AC13: with a count of 4 the first act merges; the recount in the second sees 5 and escalates.
autos 4 >"${GH_MERGED}"
run; first=$?; first_merges=$(merges)
autos 5 >"${GH_MERGED}"
run; second=$?
check "count 4 merges (AC13)" '[[ ${first} == 0 && ${first_merges} == 1 ]]'
check "recount of 5 escalates without a merge call (AC13)" '[[ ${second} == 4 && "$(merges)" == 0 ]]'
autos 6 >"${GH_MERGED}"
run; code=$?
check "count 6 (over the cap) escalates without a merge call" '[[ ${code} == 4 && "$(merges)" == 0 ]]'
echo garbage >"${GH_MERGED}"
run; code=$?
check "unknown count fails closed without merging" '[[ ${code} != 0 && "$(merges)" == 0 ]]'

# Spec 017 AC4, AC6: the spec gate. GATE=spec uses GATE_MODE_SPEC and labels the linked issue.
sgate() { : >"${GH_LOG}"; GATE=spec GATE_MODE_SPEC="${SPEC_MODE-agent}" LINKED_ISSUE="${LI-7}" DECISION_COMMENT_FILE="${tmp}/comment.md" GITHUB_STEP_SUMMARY="${tmp}/summary" "${script}" o/r 5 abc1234 2>"${tmp}/err"; }
autos 0 >"${GH_MERGED}"
sgate; code=$?
check "spec: merges and labels the linked issue agent:implement (AC4)" \
  '[[ ${code} == 0 && "$(merges)" == 1 ]] && grep -q "repos/o/r/issues/7/labels -f labels\[\]=agent:implement" "${GH_LOG}"'
check "spec: the merge is still squash with the approved sha" 'grep -q -- "-X PUT repos/o/r/pulls/5/merge -f merge_method=squash -f sha=abc1234" "${GH_LOG}"'
check "spec: the PR still gets gate:auto and the decision comment" 'grep -q "issues/5/labels.*gate:auto" "${GH_LOG}" && grep -q "issues/5/comments" "${GH_LOG}"'
check "spec: agent:implement goes only to the linked issue, not the PR" '! grep -q "issues/5/labels.*agent:implement" "${GH_LOG}"'
run
check "merge gate: never adds agent:implement" '! grep -q "agent:implement" "${GH_LOG}"'
: >"${GH_LOG}"; GATE=merge GATE_MODE_MERGE=agent LINKED_ISSUE=7 "${script}" o/r 5 abc1234 2>/dev/null; code=$?
check "GATE=merge ignores LINKED_ISSUE" '[[ ${code} == 0 ]] && ! grep -q "issues/7" "${GH_LOG}"'

: >"${tmp}/summary"
LABEL_FAIL=1 sgate; code=$?
check "spec: label failure after the merge is logged, merge stands, exit zero" \
  '[[ ${code} == 0 && "$(merges)" == 1 ]] && grep -q "agent:implement label to #7 failed" "${tmp}/summary"'
for m in human shadow AGENT true ""; do
  SPEC_MODE="${m}" sgate; code=$?
  check "spec: GATE_MODE_SPEC '${m}' never calls gh" '[[ ${code} == 2 && ! -s "${GH_LOG}" ]]'
done
: >"${GH_LOG}"; GATE=spec LINKED_ISSUE=7 GATE_MODE_MERGE=agent env -u GATE_MODE_SPEC "${script}" o/r 5 abc1234 2>/dev/null; code=$?
check "GATE_MODE_MERGE=agent alone does not let GATE=spec act" '[[ ${code} == 2 && ! -s "${GH_LOG}" ]]'
: >"${GH_LOG}"; GATE_MODE_SPEC=agent env -u GATE_MODE_MERGE -u GATE "${script}" o/r 5 abc1234 2>/dev/null; code=$?
check "GATE_MODE_SPEC=agent alone does not let the merge gate act" '[[ ${code} == 2 && ! -s "${GH_LOG}" ]]'
: >"${GH_LOG}"; GATE_MODE_MERGE=agent GATE=merge env -u GATE_MODE_SPEC "${script}" o/r 5 abc1234 2>/dev/null; code=$?
check "GATE=merge explicitly acts under GATE_MODE_MERGE" '[[ ${code} == 0 ]]'
for g in "" Spec SPEC merge2 "spec " release; do
  : >"${GH_LOG}"; GATE="${g}" GATE_MODE_MERGE=agent GATE_MODE_SPEC=agent LINKED_ISSUE=7 "${script}" o/r 5 abc1234 2>/dev/null; code=$?
  check "bad GATE '${g}' exits 2 with no gh call" '[[ ${code} == 2 && ! -s "${GH_LOG}" ]]'
done
for li in "" "x" "7; rm" "-7" "7 8" "7.5"; do
  LI="${li}" sgate; code=$?
  check "spec: LINKED_ISSUE '${li}' merges nothing and calls nothing" '[[ ${code} == 5 && ! -s "${GH_LOG}" ]]'
done
: >"${GH_LOG}"; GATE=spec GATE_MODE_SPEC=agent env -u LINKED_ISSUE "${script}" o/r 5 abc1234 2>/dev/null; code=$?
check "spec: unset LINKED_ISSUE merges nothing and calls nothing" '[[ ${code} == 5 && ! -s "${GH_LOG}" ]]'
MERGE_FAIL=409 sgate; code=$?
check "spec: 409 exits 3 and labels nothing" '[[ ${code} == 3 ]] && ! grep -q "/labels\|/comments" "${GH_LOG}"'
autos 5 >"${GH_MERGED}"
sgate; code=$?
check "spec: the shared daily cap stops it with exit 4 and no merge call" '[[ ${code} == 4 && "$(merges)" == 0 ]]'
autos 0 >"${GH_MERGED}"

((failures == 0))
