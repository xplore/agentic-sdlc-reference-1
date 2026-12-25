#!/usr/bin/env bash
# shellcheck disable=SC2016  # check() evals single-quoted conditions on purpose
# Tests decide-merge.sh (spec 020 AC6, AC7, AC9). Run from the repo root.
set -uo pipefail
script="$PWD/tools/gates/decide-merge.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

echo '{"result":"pass","head_sha":"abc1234","items":[]}' >"${tmp}/pass.json"
echo '{"result":"escalate","head_sha":"abc1234","items":[]}' >"${tmp}/fail.json"
echo '{"result":"pass","head_sha":"old9999","items":[]}' >"${tmp}/stale.json"
echo '{"result":"pass","items":[]}' >"${tmp}/nosha.json"
reasons='[{"item":"spec_match","ok":true},{"item":"tests_real","ok":true},{"item":"security","ok":true},{"item":"review_findings","ok":true}]'
# exec <name> <decision-json>: writes a gatekeeper transcript.
exec_file() { jq -nc --arg r "$2" '[{type:"result",result:$r}]' >"${tmp}/$1"; }
exec_file approve.json "{\"decision\":\"approve\",\"head_sha\":\"abc1234\",\"reasons\":${reasons}}"
exec_file other-sha.json "{\"decision\":\"approve\",\"head_sha\":\"zzz\",\"reasons\":${reasons}}"
exec_file partial.json '{"decision":"approve","head_sha":"abc1234","reasons":[{"item":"spec_match","ok":true}]}'
exec_file rc.json "{\"decision\":\"request-changes\",\"head_sha\":\"abc1234\",\"reasons\":${reasons}}"
exec_file esc.json "{\"decision\":\"escalate\",\"head_sha\":\"abc1234\",\"reasons\":[]}"
exec_file junk.json 'not json'
: >"${tmp}/empty.json"

act() { "${script}" "$@" | jq -r .action; }

check "pass + approve for this sha merges" '[[ "$(act "${tmp}/pass.json" abc1234 "${tmp}/approve.json")" == merge ]]'
check "policy failure escalates, gatekeeper answer ignored (AC6)" '[[ "$(act "${tmp}/fail.json" abc1234 "${tmp}/approve.json")" == escalate ]]'
check "policy failure escalates without any gatekeeper answer (AC6)" '[[ "$(act "${tmp}/fail.json" abc1234)" == escalate ]]'
check "policy pass for an older commit escalates" '[[ "$(act "${tmp}/stale.json" abc1234 "${tmp}/approve.json")" == escalate ]]'
check "policy pass without head_sha escalates" '[[ "$(act "${tmp}/nosha.json" abc1234 "${tmp}/approve.json")" == escalate ]]'
check "unreadable policy escalates" '[[ "$(act "${tmp}/nope.json" abc1234 "${tmp}/approve.json")" == escalate ]]'
check "gatekeeper escalate escalates (AC7)" '[[ "$(act "${tmp}/pass.json" abc1234 "${tmp}/esc.json")" == escalate ]]'
check "malformed output escalates (AC7)" '[[ "$(act "${tmp}/pass.json" abc1234 "${tmp}/junk.json")" == escalate ]]'
check "empty output escalates (AC7)" '[[ "$(act "${tmp}/pass.json" abc1234 "${tmp}/empty.json")" == escalate ]]'
check "approve for another sha escalates (AC7)" '[[ "$(act "${tmp}/pass.json" abc1234 "${tmp}/other-sha.json")" == escalate ]]'
check "approve without every check escalates" '[[ "$(act "${tmp}/pass.json" abc1234 "${tmp}/partial.json")" == escalate ]]'
for n in 0 1; do
  check "request-changes with ${n} prior comment(s) asks for changes (AC7)" \
    '[[ "$(PRIOR_REQUEST_CHANGES=${n} act "${tmp}/pass.json" abc1234 "${tmp}/rc.json")" == request-changes ]]'
done
check "request-changes after two prior comments escalates (AC7)" \
  '[[ "$(PRIOR_REQUEST_CHANGES=2 act "${tmp}/pass.json" abc1234 "${tmp}/rc.json")" == escalate ]]'
check "garbage prior count fails closed" \
  '[[ "$(PRIOR_REQUEST_CHANGES=x act "${tmp}/pass.json" abc1234 "${tmp}/rc.json")" == escalate ]]'

# AC9: release-please PRs need a feat or fix since the last release.
rel() { BRANCH=release-please--branches--main RELEASE_COMMITS="$1" act "${tmp}/pass.json" abc1234 "${tmp}/approve.json"; }
echo '["chore: x","feat(api): add y"]' >"${tmp}/feat.json"
echo '["fix: z"]' >"${tmp}/fix.json"
echo '["chore: x","docs: y"]' >"${tmp}/chore.json"
echo '[]' >"${tmp}/none.json"
check "release PR with feat merges (AC9)" '[[ "$(rel "${tmp}/feat.json")" == merge ]]'
check "release PR with fix merges (AC9)" '[[ "$(rel "${tmp}/fix.json")" == merge ]]'
check "release PR with only chore/docs escalates (AC9)" '[[ "$(rel "${tmp}/chore.json")" == escalate ]]'
check "release PR with no commits escalates (AC9)" '[[ "$(rel "${tmp}/none.json")" == escalate ]]'
check "release PR without commits file escalates (AC9)" '[[ "$(rel "${tmp}/missing.json")" == escalate ]]'
echo '["feature: add y","fixup: z","fixes: w","Feat: v"]' >"${tmp}/lookalike.json"
check "feature:/fixup: lookalike subjects do not count as feat or fix (AC9)" '[[ "$(rel "${tmp}/lookalike.json")" == escalate ]]'
check "release rule does not apply to claude/* PRs" \
  '[[ "$(BRANCH=claude/1-x RELEASE_COMMITS="${tmp}/none.json" act "${tmp}/pass.json" abc1234 "${tmp}/approve.json")" == merge ]]'

((failures == 0))
