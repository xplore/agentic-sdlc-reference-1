#!/usr/bin/env bash
# Spec 017 AC6, AC8 and AC9: spec-merged.yml runs only main's code with few rights, and only the
# gatekeeper app's own hand-offs may start the implement and mention agents. Text checks.
# shellcheck disable=SC2016  # literal ${{ }} expressions, not shell expansions
set -euo pipefail

wf=".github/workflows/spec-merged.yml"
fail() {
  echo "FAIL: $*"
  exit 1
}
code=$(sed -E 's/^\s*#.*$//' "${wf}")

# GitHub blocks pull_request_target by default in public repositories (since 2026-12-02), and it
# runs with secrets on a PR's event, so no workflow here may use it.
for f in .github/workflows/*.yml; do
  grep -q 'pull_request_target' <<<"$(sed -E 's/#.*$//' "${f}")" && fail "${f} must not use pull_request_target"
done
[[ "$(sed -n '/^on:/,/^permissions:/p' <<<"${code}" | grep -v '^$' | tr -s ' \n' ' ')" == 'on: push: branches: [main] paths: ["specs/**"] permissions: {} ' ]] ||
  fail "must run only on pushes to main that change specs/, with no default permissions"
grep -q 'actions/checkout' <<<"${code}" && fail "it needs no checkout"
[[ "$(sed -n '/^    permissions:/,/^    steps:/p' <<<"${code}" | tr -s ' \n' ' ')" == ' permissions: contents: read pull-requests: read steps: ' ]] ||
  fail "the job's own token must be read-only"
if [[ "$(grep -cE '^\s+permission-[a-z-]+:' <<<"${code}")" != 1 ]] || ! grep -q 'permission-issues: write' <<<"${code}"; then
  fail "the app token must be limited to issues: write"
fi
grep -qF '.merged_at != null and .merge_commit_sha == env.GITHUB_SHA' <<<"${code}" || fail "must act only on the PR this push merged"
grep -qF '.head.repo.full_name == env.GITHUB_REPOSITORY' <<<"${code}" || fail "must ignore fork PRs"
grep -qF '[[ -n "${ref}" ]] || { echo "::error::' <<<"${code}" || fail "a push with no PR found must fail, not pass silently"
grep -qF '=~ ^claude/([0-9]+)-spec- ]]' <<<"${code}" || fail "must match the same branch shape as the gates"
writes=$(grep -cE -- '-X (POST|PUT|PATCH|DELETE)' <<<"${code}")
if [[ "${writes}" != 1 ]] || ! grep -qF -- '-X POST "repos/${GITHUB_REPOSITORY}/issues/${ISSUE}/labels" -f '"'labels[]=agent:implement'" <<<"${code}"; then
  fail "its only write must be adding agent:implement"
fi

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
