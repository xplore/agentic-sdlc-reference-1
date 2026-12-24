#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check() evals single-quoted conditions on purpose
# Tests post-shadow-decision.sh in DRY_RUN mode (spec 016 AC7). Run from the repo root.
set -uo pipefail

script="$PWD/tools/gates/post-shadow-decision.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

cd "${tmp}" || exit 1
"${OLDPWD}/tools/gates/check-merge-policy.sh" "${OLDPWD}/tools/gates/fixtures/pass.json" >policy.json
sha=$(jq -r .head_sha policy.json)

# agent <result text>: writes a transcript whose final result is that text.
agent() { jq -n --arg r "$1" '[{type: "system"}, {type: "result", result: $r}]' >exec.json; }
run() { DRY_RUN=1 PR=7 HEAD_SHA="${sha}" CODE="$1" EXEC_FILE="${2:-}" "${script}"; }
ok_reasons='[{"item":"spec_match","ok":true,"detail":"matches"},{"item":"tests_real","ok":true,"detail":"real"}]'

agent "{\"decision\":\"approve\",\"head_sha\":\"${sha}\",\"reasons\":${ok_reasons}}"
out=$(run 0 exec.json)
check "approve is shown with the policy table" '[[ "${out}" == *"Decision: \`approve\`"* && "${out}" == *"checks_green"* && "${out}" == *"tests_real"* ]]'
check "comment starts with the sticky marker" '[[ "${out}" == "<!-- gate-decision-shadow -->"* ]]'
check "says a person still merges" '[[ "${out}" == *"A person still decides and merges"* ]]'

agent "\`\`\`json
{\"decision\":\"request-changes\",\"head_sha\":\"${sha}\",\"reasons\":${ok_reasons},\"requested_changes\":[\"add a test\"]}
\`\`\`"
out=$(run 0 exec.json)
check "fenced JSON is accepted and asks are listed" '[[ "${out}" == *"request-changes"* && "${out}" == *"- add a test"* ]]'

agent "I think this is fine."
check "prose instead of JSON escalates" '[[ "$(run 0 exec.json)" == *"Decision: \`escalate\`"*"not valid JSON"* ]]'
agent "{\"decision\":\"merge it\",\"head_sha\":\"${sha}\"}"
check "unknown decision escalates" '[[ "$(run 0 exec.json)" == *"Decision: \`escalate\`"*"unknown decision"* ]]'
agent '{"decision":"approve","head_sha":"0ld","reasons":[]}'
check "decision for another commit escalates" '[[ "$(run 0 exec.json)" == *"Decision: \`escalate\`"*"another commit"* ]]'
agent "{\"decision\":\"approve\",\"head_sha\":\"${sha}\",\"reasons\":[{\"item\":\"security\",\"ok\":false,\"detail\":\"x\"}]}"
check "approve with a failing reason escalates" '[[ "$(run 0 exec.json)" == *"Decision: \`escalate\`"*"failing reason"* ]]'
check "no transcript escalates" '[[ "$(run 0 "")" == *"Decision: \`escalate\`"*"no answer"* ]]'
check "a failed policy escalates without the agent" '[[ "$(run 1 "")" == *"Decision: \`escalate\`"*"merge policy failed"* ]]'
check "unevaluable facts escalate" '[[ "$(run 2 "")" == *"Decision: \`escalate\`"*"could not be evaluated"* ]]'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all post-shadow-decision cases passed"
