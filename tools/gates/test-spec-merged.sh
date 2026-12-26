#!/usr/bin/env bash
# Spec 017 AC6, AC8 and AC9: spec-merged.yml is safe under pull_request_target, and only the
# gatekeeper app's own hand-offs may start the implement and mention agents. Text checks.
# shellcheck disable=SC2016  # literal ${{ }} expressions, not shell expansions
set -euo pipefail

wf=".github/workflows/spec-merged.yml"
fail() {
  echo "FAIL: $*"
  exit 1
}
code=$(sed -E 's/^\s*#.*$//' "${wf}")

grep -q 'pull_request_target:' <<<"${code}" || fail "must trigger on pull_request_target"
grep -qE 'types: \[closed\]' <<<"${code}" || fail "must trigger on closed only"
grep -q 'actions/checkout' <<<"${code}" && fail "must never check out anything (pull_request_target runs with secrets)"
grep -q "github.event.pull_request.merged == true" <<<"${code}" || fail "must act only on merged PRs"
grep -q "github.event.pull_request.head.repo.full_name == github.repository" <<<"${code}" || fail "must ignore fork PRs"
grep -q "contains(github.event.pull_request.head.ref, '-spec-')" <<<"${code}" || fail "must act only on spec branches"
[[ "$(grep -c 'permissions: {}' <<<"${code}")" == 2 ]] || fail "workflow and job must hold no GITHUB_TOKEN permissions"
if [[ "$(grep -cE '^\s+permission-[a-z-]+:' <<<"${code}")" != 1 ]] || ! grep -q 'permission-issues: write' <<<"${code}"; then
  fail "the app token must be limited to issues: write"
fi
writes=$(grep -cE -- '-X (POST|PUT|PATCH|DELETE)' <<<"${code}")
if [[ "${writes}" != 1 ]] || ! grep -E -- '-X POST' <<<"${code}" | grep -q 'issues/${issue}/labels'; then
  fail "its only write must be adding the label"
fi
grep -q "labels\[\]=agent:implement'" <<<"${code}" || fail "it may add only agent:implement"
grep -q '\${{ *github.event.pull_request.head.ref *}}' <<<"$(grep -v 'HEAD_REF:' <<<"${code}" | grep -v 'if:\|startsWith\|contains')" &&
  fail "the branch name may reach the shell only through env (HEAD_REF)"

grep -qF '=~ ^claude/([0-9]+)-spec- ]]' <<<"${code}" || fail "must match the same branch shape as the gates"

# The gatekeeper app may start the two agents it hands work to, and no other bot may.
bot='taskflow-gatekeeper[bot]'
for f in agent-implement agent-mention; do
  [[ "$(grep -E '^ +allowed_bots:' ".github/workflows/${f}.yml")" == "          allowed_bots: \"${bot}\"" ]] ||
    fail "${f}.yml must allow exactly ${bot}"
done
mention=$(sed -E 's/^\s*#.*$//' .github/workflows/agent-mention.yml | tr -s ' \n' ' ')
grep -qF "github.event_name == 'issue_comment' && github.event.comment.user.login == '${bot}' && startsWith(github.event.comment.body, '<!-- gate-request-changes -->') && contains(github.event.comment.body, '@claude')" <<<"${mention}" ||
  fail "agent-mention.yml may accept the gatekeeper only for its marked change requests"
grep -qF 'marker="<!-- gate-request-changes -->"' tools/gates/act-merge.sh || fail "the marker differs from the one act-merge.sh writes"

# A dropped spec-gate run tells the linked issue too, not only the PR.
grep -qF 'targets+=("${ISSUE}")' .github/workflows/gate-spec.yml || fail "act-dropped must also label the linked issue"

echo "spec-merged and the gatekeeper hand-offs are safe"
