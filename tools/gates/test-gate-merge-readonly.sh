#!/usr/bin/env bash
# Spec 016 AC6/AC8 and spec 017 AC9: a gate workflow (default gate-merge.yml; pass
# gate-spec.yml) and the gatekeeper agent stay decision-only. Text checks.
set -euo pipefail

wf="${1:-.github/workflows/gate-merge.yml}"
agent=".claude/agents/gatekeeper.md"
post="tools/gates/post-shadow-decision.sh"
fail() {
  echo "FAIL: $*"
  exit 1
}

# The workflow, comments stripped: no merge, label, approval, dispatch, app token or PR checkout.
code=$(sed -E 's/^\s*#.*$//' "${wf}")
if grep -nE 'pulls/[^ ]*/merge|gh pr (merge|review|edit)|/labels|--approve|dispatches|gh workflow run|ref: *\$\{\{ *github\.event\.workflow_run\.head' <<<"${code}"; then
  fail "$(basename "${wf}") must not merge, label, approve, dispatch or check out the PR"
fi
[[ "$(sed -n '/^permissions:/,/^[a-z]/p' "${wf}" | grep -cE '^  [a-z-]+:')" == 1 ]] || fail "top-level permissions must be contents: read only"
if grep -nE '^ +(contents|actions|checks|issues|deployments|statuses|packages): *write' "${wf}"; then fail "only pull-requests: write is allowed"; fi

# job <name>: that job's block. perms <name>: its permissions as a sorted list.
job() { awk -v j="  $1:" '$0 == j {on=1; print; next} on && /^  [a-z]/ {exit} on' "${wf}"; }
perms() { job "$1" | sed -n '/^    permissions:/,/^    [a-z]/p' | grep -E '^      [a-z-]+:' | tr -d ' ' | sort | paste -sd,; }
[[ "$(job policy)" == *"needs.mode.outputs.mode == 'shadow'"* ]] || fail "the decision job must run in shadow mode only (agent mode acts from #77)"
[[ "$(perms policy)" == "checks:read,contents:read,pull-requests:read" ]] || fail "policy job permissions changed: $(perms policy)"
[[ "$(perms gatekeeper)" == "contents:read,issues:read,pull-requests:read" ]] || fail "gatekeeper job must be read-only: $(perms gatekeeper)"
[[ "$(perms post)" == "contents:read,pull-requests:write" ]] || fail "post job permissions changed: $(perms post)"
# The one app token (spec 020 AC1): in the policy job only, metadata-only, and only its app-slug
# output is used. Its token output is never read, so it cannot authenticate anything.
[[ "$(grep -c 'create-github-app-token' <<<"${code}")" == 1 ]] || fail "exactly one app token step is allowed"
[[ "$(job policy)" == *create-github-app-token* ]] || fail "the app token step must be in the policy job"
[[ "$(job policy | grep -cE '^ +permission-[a-z-]+:')" == 1 && "$(job policy)" == *"permission-metadata: read"* ]] ||
  fail "the policy job's app token must be metadata: read only"
grep -qE 'steps\.app\.outputs\.token' <<<"${code}" && fail "the app token itself must never be used"
# shellcheck disable=SC2016  # a literal ${{ }} expression, not a shell expansion
[[ "$(grep -c 'GATEKEEPER_LOGIN: ${{ steps.app.outputs.app-slug }}\[bot\]' <<<"${code}")" == 1 ]] ||
  fail "the gather step must get GATEKEEPER_LOGIN from the app-slug output"
grep -q "id-token" <<<"${code}" && fail "no job may hold id-token: it would let the action mint the write-capable app token"
# Job text is captured first, so no early-exiting grep can hit SIGPIPE under pipefail.
gk=$(job gatekeeper)
# shellcheck disable=SC2016  # a literal ${{ }} expression, not a shell expansion
[[ "${gk}" == *'github_token: ${{ github.token }}'* ]] || fail "the gatekeeper must get the read-only GITHUB_TOKEN explicitly"
[[ "${gk}" == *GH_TOKEN* ]] && fail "the gatekeeper job may not set GH_TOKEN"
[[ "${gk}" == *claude-code-action* ]] || fail "the agent must run in the gatekeeper job"
for j in policy post mode; do [[ "$(job "${j}")" == *claude-code-action* ]] && fail "the agent may run only in the gatekeeper job, not ${j}"; done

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
grep -E -- '-X (POST|PATCH|PUT|DELETE)' "${post}" | grep -vqE 'issues/(\$\{PR\}/comments|comments/\$\{existing\})' && fail "post-shadow-decision.sh may only write its PR comment"

# Only the reviewer may post PR reviews, and no agent may call the API directly, so a verdict
# marker cannot be forged by another agent under the same claude[bot] login (spec 016).
for f in .github/workflows/agent-*.yml; do
  t=$(grep -oE -- '--allowedTools "[^"]*"' "${f}" || true)
  [[ "${t}" == *"gh api"* ]] && fail "${f} lets an agent call gh api"
  [[ "${f}" != *agent-review.yml && "${t}" == *"gh pr review"* ]] && fail "${f} lets a non-reviewer agent post PR reviews"
done

echo "$(basename "${wf}") is decision-only"
