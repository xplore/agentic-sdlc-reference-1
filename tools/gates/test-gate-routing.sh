#!/usr/bin/env bash
# Spec 017: each claude/* PR goes to exactly one gate (spec PRs to gate-spec.yml, all others to
# gate-merge.yml). Text checks.
# shellcheck disable=SC2016  # literal ${...} text matched in workflow files, not expansions
set -euo pipefail

fail() {
  echo "FAIL: $*"
  exit 1
}

# Routing: each workflow's route step uses the same exact branch shape, the merge gate takes the
# non-spec side and the spec gate the spec side, and the mode output is human when not routed.
for wf in .github/workflows/gate-merge.yml .github/workflows/gate-spec.yml; do
  grep -qF '=~ ^claude/[0-9]+-spec- ]]' "${wf}" || fail "${wf}: route must match ^claude/[0-9]+-spec-"
  grep -qF "steps.route.outputs.mine == 'true' && steps.gate.outputs.mode || 'human'" "${wf}" ||
    fail "${wf}: mode must be human unless this gate applies"
  grep -qF -- "-spec-')" "${wf}" && fail "${wf}: no loose '-spec-' substring routing"
done
grep -qF '[[ "${spec}" == "false" ]]' .github/workflows/gate-merge.yml || fail "gate-merge.yml must take non-spec PRs"
grep -qF '[[ "${spec}" == "true" ]]' .github/workflows/gate-spec.yml || fail "gate-spec.yml must take spec PRs"

# Behaviour: the same regex on sample branches.
route() { [[ "$1" =~ ^claude/[0-9]+-spec- ]] && echo spec || echo merge; }
[[ "$(route claude/76-spec-gate-spec-agent-mode)" == spec ]] || fail "spec branch goes to the spec gate"
[[ "$(route claude/12-add-spec-validation)" == merge ]] || fail "a code branch mentioning spec goes to the merge gate"
[[ "$(route claude/docs-85-spec-notes)" == merge ]] || fail "a docs branch goes to the merge gate"
[[ "$(route claude/76-gate-spec-agent-mode)" == merge ]] || fail "an implementation branch goes to the merge gate"

echo "each claude/* PR goes to exactly one gate"
