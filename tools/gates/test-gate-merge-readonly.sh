#!/usr/bin/env bash
# Spec 016 AC6/AC8, spec 017 AC9 and spec 020 AC8/AC10/AC13/AC14: a gate workflow (default
# gate-merge.yml; pass gate-spec.yml) is decision-only outside its act and act-dropped jobs, and
# those two act only in agent mode, through the scripts under tools/gates/. Text checks.
set -euo pipefail

wf="${1:-.github/workflows/gate-merge.yml}"
agent=".claude/agents/gatekeeper.md"
post="tools/gates/post-shadow-decision.sh"
fail() {
  echo "FAIL: $*"
  exit 1
}

# job <name>: that job's block. perms <name>: its permissions as a sorted list.
job() { awk -v j="  $1:" '$0 == j {on=1; print; next} on && /^  [a-z]/ {exit} on' "${wf}"; }
perms() { job "$1" | sed -n '/^    permissions:/,/^    [a-z]/p' | grep -E '^      [a-z-]+:' | tr -d ' ' | sort | paste -sd,; }

# The workflow, comments stripped. decision: the same without the act and act-dropped jobs.
code=$(sed -E 's/^\s*#.*$//' "${wf}")
decision=$(awk '/^  act(-dropped)?:$/ {skip=1; next} skip && /^  [a-z]/ {skip=0} !skip' "${wf}" | sed -E 's/^\s*#.*$//')
# Outside the act jobs: no merge, label, comment write, approval, dispatch or PR checkout.
if grep -nE 'pulls/[^ ]*/merge|gh pr (merge|review|edit)|/labels|--approve|dispatches|gh workflow run|-X (POST|PUT|PATCH|DELETE)|act-merge\.sh|merge-approved\.sh|ref: *\$\{\{ *github\.event\.workflow_run\.head' <<<"${decision}"; then
  fail "$(basename "${wf}") must not merge, label, approve, dispatch or check out the PR"
fi
[[ "$(sed -n '/^permissions:/,/^[a-z]/p' "${wf}" | grep -cE '^  [a-z-]+:')" == 1 ]] || fail "top-level permissions must be contents: read only"
if grep -nE '^ +(contents|actions|checks|deployments|statuses|packages): *write' "${wf}"; then fail "contents, actions, checks, deployments, statuses and packages may never be write"; fi
if grep -nE '^ +issues: *write' <<<"${decision}"; then fail "only act-dropped may hold issues: write"; fi

policy_if=$(job policy | grep -m1 -E '^    if:')
[[ "${policy_if}" == "    if: needs.mode.outputs.mode == 'shadow'" || "${policy_if}" == "    if: needs.mode.outputs.mode == 'shadow' || needs.mode.outputs.mode == 'agent'" ]] ||
  fail "the policy job must run in shadow or agent mode only: ${policy_if}"
# The shadow comment job: exactly this condition wherever the policy job can run in agent mode.
if [[ "${policy_if}" == *agent* ]]; then
  grep -qxF "    if: \${{ !cancelled() && needs.mode.outputs.mode == 'shadow' && needs.policy.outputs.ready == 'true' }}" <<<"$(job post)" ||
    fail "the shadow post job must run in shadow mode only"
fi
[[ "$(perms policy)" == "checks:read,contents:read,pull-requests:read" ]] || fail "policy job permissions changed: $(perms policy)"
[[ "$(perms gatekeeper)" == "contents:read,issues:read,pull-requests:read" ]] || fail "gatekeeper job must be read-only: $(perms gatekeeper)"
[[ "$(perms post)" == "contents:read,pull-requests:write" ]] || fail "post job permissions changed: $(perms post)"
# The policy job's app token (spec 020 AC1): metadata-only, and only its app-slug output is used.
# A second app token may exist only in the act job; no token output is read outside it.
[[ "$(grep -c 'create-github-app-token' <<<"${decision}")" == 1 ]] || fail "exactly one app token step is allowed outside the act job"
[[ "$(job policy)" == *create-github-app-token* ]] || fail "the app token step must be in the policy job"
[[ "$(job policy | grep -cE '^ +permission-[a-z-]+:')" == 1 && "$(job policy)" == *"permission-metadata: read"* ]] ||
  fail "the policy job's app token must be metadata: read only"
grep -qE 'steps\.app\.outputs\.token' <<<"${decision}" && fail "the app token itself must never be used outside the act job"
# shellcheck disable=SC2016  # a literal ${{ }} expression, not a shell expansion
[[ "$(grep -c 'GATEKEEPER_LOGIN: ${{ steps.app.outputs.app-slug }}\[bot\]' <<<"$(job policy)")" -ge 1 ]] ||
  fail "the gather step must get GATEKEEPER_LOGIN from the app-slug output"
grep -q "id-token" <<<"${code}" && fail "no job may hold id-token: it would let the action mint the write-capable app token"
# Job text is captured first, so no early-exiting grep can hit SIGPIPE under pipefail.
gk=$(job gatekeeper)
# shellcheck disable=SC2016  # a literal ${{ }} expression, not a shell expansion
[[ "${gk}" == *'github_token: ${{ github.token }}'* ]] || fail "the gatekeeper must get the read-only GITHUB_TOKEN explicitly"
[[ "${gk}" == *GH_TOKEN* ]] && fail "the gatekeeper job may not set GH_TOKEN"
[[ "${gk}" == *claude-code-action* ]] || fail "the agent must run in the gatekeeper job"
for j in policy post mode act act-dropped; do [[ "$(job "${j}")" == *claude-code-action* ]] && fail "the agent may run only in the gatekeeper job, not ${j}"; done

# The act jobs (spec 020). A workflow without an act job must have no act-dropped job and no
# write token at all; one with an act job must pin every condition below.
# Comments stripped, so a comment that mentions a command cannot fail or satisfy a check.
act=$(job act | sed -E 's/^\s*#.*$//')
dropped=$(job act-dropped | sed -E 's/^\s*#.*$//')
if [[ -z "${act}" ]]; then
  [[ -z "${dropped}" ]] || fail "act-dropped without an act job"
  grep -q 'steps.app.outputs.token' <<<"${code}" && fail "no job may use an app token without an act job"
else
  grep -qxF "    if: \${{ !cancelled() && needs.mode.outputs.mode == 'agent' && needs.policy.outputs.ready == 'true' }}" <<<"${act}" ||
    fail "the act job must run only in agent mode on a ready policy result (AC8)"
  { grep -qxF '      group: gate-act' <<<"${act}" && grep -qxF '      cancel-in-progress: false' <<<"${act}"; } ||
    fail "the act job must queue in the shared gate-act group without cancelling (AC13)"
  [[ "$(perms act)" == "contents:read" ]] || fail "the act job's GITHUB_TOKEN must be contents: read only: $(perms act)"
  [[ "$(grep -c create-github-app-token <<<"${act}")" == 1 ]] || fail "the act job must create exactly one app token"
  [[ "$(grep -E '^ +permission-[a-z-]+:' <<<"${act}" | tr -d ' ' | sort | paste -sd,)" == \
    "permission-contents:write,permission-issues:write,permission-pull-requests:write" ]] ||
    fail "the act job's app token must be contents, issues and pull-requests write only (no workflows)"
  # Every write goes through the reviewed scripts; the job itself makes no API call.
  grep -qE 'gh api|gh pr|curl|-X (POST|PUT|PATCH|DELETE)' <<<"${act}" && fail "the act job may write only through act-merge.sh"
  { grep -q 'tools/gates/decide-merge.sh' <<<"${act}" && grep -q 'tools/gates/act-merge.sh' <<<"${act}"; } ||
    fail "the act job must run decide-merge.sh and then act-merge.sh"
  # The gate comes from the file name (gate-merge.yml, gate-spec.yml); its mode variable must carry
  # the resolved mode, never a literal, so act-merge.sh refuses anything but agent.
  gate=$(basename "${wf}" .yml); gate="${gate#gate-}"
  [[ "${gate}" == merge || "${gate}" == spec ]] || fail "unknown gate workflow ${wf}"
  # shellcheck disable=SC2016  # literal ${{ }} expressions, not shell expansions
  grep -qxF "          GATE_MODE_${gate^^}: \${{ needs.mode.outputs.mode }}" <<<"${act}" ||
    fail "act-merge.sh must get the resolved ${gate} mode, so it refuses anything but agent"
  [[ "$(grep -cE '^ +GATE_MODE_[A-Z]+:' <<<"${act}")" == 1 ]] || fail "the act job must set exactly one gate mode variable"
  if [[ "${gate}" == spec ]]; then
    # shellcheck disable=SC2016  # a literal ${{ }} expression, not a shell expansion
    { grep -qxF '          GATE: spec' <<<"${act}" &&
      grep -qxF '          REQUIRED_CHECKS: issue_fit,criteria_testable,scope,open_questions' <<<"${act}" &&
      grep -qxF '          LINKED_ISSUE: ${{ needs.policy.outputs.issue }}' <<<"${act}"; } ||
      fail "the spec act job must pass GATE=spec, the four spec checks and the linked issue"
  else
    grep -qE '^ +(GATE|REQUIRED_CHECKS|LINKED_ISSUE):' <<<"${act}" && fail "the merge act job must use the merge defaults"
  fi
  grep -qE '^ +ref:' <<<"${act}" && fail "the act job must check out the base branch only"

  # AC7: the earlier request-changes count reaches decide-merge.sh, and an unreadable one is 99.
  pol=$(job policy)
  # shellcheck disable=SC2016  # literal workflow text, not shell expansions
  { grep -qF 'prior=$(tools/gates/count-prior-request-changes.sh "${GITHUB_REPOSITORY}" "${PR}") || prior=99' <<<"${pol}" &&
    grep -qF '[[ "${prior}" =~ ^[0-9]+$ ]] || prior=99' <<<"${pol}"; } ||
    fail "the policy job must count earlier change requests and use 99 when the count is unreadable"
  # shellcheck disable=SC2016  # a literal ${{ }} expression, not a shell expansion
  grep -qxF '          PRIOR_REQUEST_CHANGES: ${{ needs.policy.outputs.prior }}' <<<"${act}" ||
    fail "the act job must pass the earlier request-changes count to decide-merge.sh"

  grep -qxF "    if: always() && needs.act.result == 'cancelled'" <<<"${dropped}" ||
    fail "act-dropped must run exactly when the act job is cancelled (AC14)"
  grep -qE '^    needs: .*\bact\b' <<<"${dropped}" || fail "act-dropped must need the act job"
  [[ "$(perms act-dropped)" == "issues:write,pull-requests:write" ]] || fail "act-dropped permissions changed: $(perms act-dropped)"
  grep -qE 'concurrency|create-github-app-token|/merge|act-merge|merge-approved' <<<"${dropped}" &&
    fail "act-dropped must sit outside gate-act, hold no app token and never merge"
  { [[ "$(grep -cE -- '-X (POST|PUT|PATCH|DELETE)' <<<"${dropped}")" == 2 ]] &&
    grep -q 'labels\[\]=needs-human' <<<"${dropped}"; } ||
    fail "act-dropped may only add needs-human and post one comment"
fi

# The agent's tools in the workflow: read-only gh only, no git, no edits, no MCP writers.
tools=$(grep -oE -- '--allowedTools "[^"]*"' "${wf}")
[[ -n "${tools}" ]] || fail "the gatekeeper must have an explicit --allowedTools list"
for t in Edit Write "gh pr comment" "gh pr review" "gh pr merge" "gh pr edit" "gh issue comment" "gh issue edit" "gh api" "gh workflow" "Bash(git" mcp__; do
  [[ "${tools}" == *"${t}"* ]] && fail "gatekeeper may not use ${t}"
done

# The agent definition: read-only tools, structured output.
grep -qE '^tools: Read, Grep, Glob, Bash$' "${agent}" || fail "gatekeeper tools must be Read, Grep, Glob, Bash"
for d in approve request-changes escalate; do grep -q "${d}" "${agent}" || fail "gatekeeper must document ${d}"; done

# The posting script: its only writes are one PR comment (create or update).
writes=$(grep -cE -- '-X (POST|PATCH|PUT|DELETE)' "${post}")
[[ "${writes}" == 2 ]] || fail "post-shadow-decision.sh must have exactly two writes (create or update one comment)"
grep -vqE 'issues/(\$\{PR\}/comments|comments/\$\{existing\})' <<<"$(grep -E -- '-X (POST|PATCH|PUT|DELETE)' "${post}")" && fail "post-shadow-decision.sh may only write its PR comment"

# Only the reviewer may post PR reviews, and no agent may call the API directly, so a verdict
# marker cannot be forged by another agent under the same claude[bot] login (spec 016).
for f in .github/workflows/agent-*.yml; do
  t=$(grep -oE -- '--allowedTools "[^"]*"' "${f}" || true)
  [[ "${t}" == *"gh api"* ]] && fail "${f} lets an agent call gh api"
  [[ "${f}" != *agent-review.yml && "${t}" == *"gh pr review"* ]] && fail "${f} lets a non-reviewer agent post PR reviews"
done

echo "$(basename "${wf}") is decision-only"
