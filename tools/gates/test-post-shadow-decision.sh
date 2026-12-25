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
run() { DRY_RUN=1 REQUIRED_REASONS="${REQUIRED_REASONS:-}" GATE_NAME="${GATE_NAME:-}" PR=7 HEAD_SHA="${sha}" CODE="$1" EXEC_FILE="${2:-}" "${script}"; }
ok_reasons='[{"item":"spec_match","ok":true,"detail":"matches"},{"item":"tests_real","ok":true,"detail":"real"},{"item":"security","ok":true,"detail":"safe"},{"item":"review_findings","ok":true,"detail":"resolved"}]'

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
check "reasons with a non-object item escalate" 'agent "{\"decision\":\"approve\",\"head_sha\":\"${sha}\",\"reasons\":[1]}"; [[ "$(run 0 exec.json)" == *"malformed"* ]]'
# Re-set: the check above wrote its own transcript.
agent '{"decision":"approve","head_sha":"0ld","reasons":[]}'
check "decision for another commit escalates" '[[ "$(run 0 exec.json)" == *"Decision: \`escalate\`"*"another commit"* ]]'
agent "{\"decision\":\"approve\",\"head_sha\":\"${sha}\",\"reasons\":[{\"item\":\"security\",\"ok\":false,\"detail\":\"x\"}]}"
check "approve with a failing reason escalates" '[[ "$(run 0 exec.json)" == *"Decision: \`escalate\`"*"every check"* ]]'
for v in '"approve"' 123 '[]' null; do
  agent "${v}"
  check "non-object answer ${v} escalates" '[[ "$(run 0 exec.json)" == *"Decision: \`escalate\`"* ]]'
done
agent "{\"decision\":\"approve\",\"head_sha\":\"${sha}\",\"reasons\":[]}"
check "approve with no reasons escalates" '[[ "$(run 0 exec.json)" == *"Decision: \`escalate\`"*"every check"* ]]'
agent "{\"decision\":\"approve\",\"head_sha\":\"${sha}\",\"reasons\":[{\"item\":\"spec_match\",\"ok\":true,\"detail\":\"x\"}]}"
check "approve missing three checks escalates" '[[ "$(run 0 exec.json)" == *"Decision: \`escalate\`"*"every check"* ]]'
agent "{\"decision\":\"approve\",\"head_sha\":\"${sha}\",\"reasons\":\"all good\"}"
check "reasons that are not a list escalate" '[[ "$(run 0 exec.json)" == *"Decision: \`escalate\`"*"malformed"* ]]'
agent "{\"decision\":\"request-changes\",\"head_sha\":\"${sha}\",\"reasons\":[{\"item\":\"security\",\"ok\":false,\"detail\":\"ping @xplore [x](https://evil) | col\"}],\"requested_changes\":\"not a list\"}"
out=$(run 0 exec.json)
check "agent text cannot @mention, link or break the table" '[[ "${out}" != *"@xplore"* && "${out}" != *"](https"* && "${out}" == *"| security | ❌ | ping @"*"xplore x(https://evil)  col |"* ]]'
check "requested_changes that is not a list is ignored" '[[ "${out}" != *"Changes it would ask for"* ]]'
tok="sk-ant-oat01-$(printf 'A%.0s' {1..50})"
agent "{\"decision\":\"escalate\",\"head_sha\":\"${sha}\",\"reasons\":[{\"item\":\"security\",\"ok\":false,\"detail\":\"env has ${tok} and ghs_abcdef123 and $(printf 'x%.0s' {1..400})\"}]}"
out=$(run 0 exec.json)
check "credential-shaped text is redacted" '[[ "${out}" != *"sk-ant-"* && "${out}" != *"ghs_abc"* && "${out}" == *"REDACTED"* ]]'
check "agent text is capped" '[[ "$(grep "| security |" <<<"${out}" | wc -c)" -lt 400 ]]'
printf 'not json' >exec.json
check "an unreadable transcript escalates and still posts" '[[ "$(run 0 exec.json)" == *"Decision: \`escalate\`"*"could not be read"* ]]'
# Spec mode: approve must carry the spec gate's four checks, not the merge gate's.
spec_reasons='[{"item":"issue_fit","ok":true,"detail":"a"},{"item":"criteria_testable","ok":true,"detail":"b"},{"item":"scope","ok":true,"detail":"c"},{"item":"open_questions","ok":true,"detail":"d"}]'
agent "{\"decision\":\"approve\",\"head_sha\":\"${sha}\",\"reasons\":${spec_reasons}}"
check "spec mode: approve with the spec checks passes" '[[ "$(REQUIRED_REASONS=issue_fit,criteria_testable,scope,open_questions run 0 exec.json)" == *"Decision: \`approve\`"* ]]'
check "merge mode: the same answer lacks the merge checks and escalates" '[[ "$(run 0 exec.json)" == *"Decision: \`escalate\`"* ]]'
agent "{\"decision\":\"approve\",\"head_sha\":\"${sha}\",\"reasons\":${ok_reasons}}"
check "spec mode: merge checks do not satisfy the spec gate" '[[ "$(REQUIRED_REASONS=issue_fit,criteria_testable,scope,open_questions run 0 exec.json)" == *"Decision: \`escalate\`"* ]]'
check "no transcript escalates" '[[ "$(run 0 "")" == *"Decision: \`escalate\`"*"no answer"* ]]'
check "a failed policy escalates without the agent" '[[ "$(run 1 "")" == *"Decision: \`escalate\`"*"merge policy failed"* ]]'
check "spec gate wording names the spec policy" '[[ "$(GATE_NAME=spec run 1 "")" == *"spec policy failed"* ]]'
check "unevaluable facts escalate" '[[ "$(run 2 "")" == *"Decision: \`escalate\`"*"could not be evaluated"* ]]'

# Posting (not DRY_RUN) with a stubbed gh: first run creates the comment, a later run updates it,
# and comments by anyone else, or without the marker, are never touched.
mkdir bin
cat >bin/gh <<'STUB'
#!/usr/bin/env bash
echo "$*" | cut -c1-80 >>gh.log
case "$*" in
  *"/comments?per_page=100 --paginate") cat comments.json ;;
  *) ;;
esac
STUB
chmod +x bin/gh
post() { PATH="${PWD}/bin:${PATH}" GITHUB_REPOSITORY=o/r PR=7 HEAD_SHA="${sha}" CODE=1 EXEC_FILE='' "${script}" >/dev/null; }
printf '%s\n' '[{"id":5,"user":{"login":"someone"},"body":"<!-- gate-decision-shadow --> fake"}]' '[]' >comments.json
: >gh.log; post
check "first run creates one comment" '[[ "$(grep -c -- "-X POST repos/o/r/issues/7/comments" gh.log)" == 1 && "$(grep -c -- "-X PATCH" gh.log)" == 0 ]]'
printf '%s\n' '[{"id":5,"user":{"login":"someone"},"body":"<!-- gate-decision-shadow --> fake"}]' '[{"id":9,"user":{"login":"github-actions[bot]"},"body":"<!-- gate-decision-shadow -->\nold"}]' >comments.json
: >gh.log; post
check "later run updates its own comment on page 2 and posts none" '[[ "$(grep -c -- "-X PATCH repos/o/r/issues/comments/9" gh.log)" == 1 && "$(grep -c -- "-X POST" gh.log)" == 0 ]]'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all post-shadow-decision cases passed"
