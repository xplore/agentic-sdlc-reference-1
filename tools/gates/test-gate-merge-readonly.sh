#!/usr/bin/env bash
# Spec 016 AC6 and AC8: the gate workflow and the gatekeeper agent stay decision-only. Text checks.
set -euo pipefail

wf=".github/workflows/gate-merge.yml"
agent=".claude/agents/gatekeeper.md"
post="tools/gates/post-shadow-decision.sh"
fail() {
  echo "FAIL: $*"
  exit 1
}

# The workflow, comments stripped: no merge, label, approval, dispatch, app token or PR checkout.
code=$(sed -E 's/^\s*#.*$//' "${wf}")
if grep -nE 'pulls/[^ ]*/merge|gh pr (merge|review|edit)|/labels|--approve|dispatches|gh workflow run|create-github-app-token|ref: *\$\{\{ *github\.event\.workflow_run\.head' <<<"${code}"; then
  fail "gate-merge.yml must not merge, label, approve, dispatch, mint an app token or check out the PR"
fi
grep -q "needs.mode.outputs.mode == 'shadow'" "${wf}" || fail "the decision job must run in shadow mode only (agent mode acts from #77)"
[[ "$(sed -n '/^permissions:/,/^[a-z]/p' "${wf}" | grep -cE '^  [a-z-]+:')" == 1 ]] || fail "top-level permissions must be contents: read only"
if grep -nE '^ +(contents|actions|checks|issues|deployments|statuses|packages): *write' "${wf}"; then fail "only pull-requests: write is allowed"; fi

# The shadow job's permissions, exactly: read code, write its one comment, OIDC for the action.
perms=$(sed -n '/^  shadow:/,/^    env:/p' "${wf}" | sed -n '/^    permissions:/,/^    [a-z]/p' | grep -E '^      [a-z-]+:' | tr -d ' ' | sort | paste -sd,)
[[ "${perms}" == "contents:read,id-token:write,pull-requests:write" ]] || fail "shadow job permissions must be exactly contents: read, id-token: write, pull-requests: write (got ${perms})"

# GITHUB_TOKEN only in the steps that need it, never at job level where the agent step inherits it.
if sed -n '/^  shadow:/,/^    steps:/p' "${wf}" | grep -q 'GH_TOKEN'; then fail "GH_TOKEN must be set per step, not on the shadow job"; fi
# shellcheck disable=SC2016  # a literal ${{ }} expression, not a shell expansion
[[ "$(grep -c 'GH_TOKEN: \${{ github.token }}' "${wf}")" == 2 ]] || fail "GH_TOKEN must be set on exactly the policy and post steps"

# The agent's tools in the workflow: read-only gh and git only.
tools=$(grep -oE -- '--allowedTools "[^"]*"' "${wf}")
for t in Edit Write "gh pr comment" "gh pr review" "gh pr merge" "gh api" "git push" mcp__; do
  [[ "${tools}" == *"${t}"* ]] && fail "gatekeeper may not use ${t}"
done

# The agent definition: read-only tools, structured output.
grep -qE '^tools: Read, Grep, Glob, Bash$' "${agent}" || fail "gatekeeper tools must be Read, Grep, Glob, Bash"
for d in approve request-changes escalate; do grep -q "${d}" "${agent}" || fail "gatekeeper must document ${d}"; done

# The posting script: its only writes are one PR comment (create or update).
writes=$(grep -cE -- '-X (POST|PATCH|PUT|DELETE)' "${post}")
[[ "${writes}" == 2 ]] || fail "post-shadow-decision.sh must have exactly two writes (create or update one comment)"
grep -E -- '-X (POST|PATCH|PUT|DELETE)' "${post}" | grep -vqE 'issues/(\$\{PR\}/comments|comments/\$\{existing\})' && fail "post-shadow-decision.sh may only write its PR comment"

echo "gate-merge is decision-only"
