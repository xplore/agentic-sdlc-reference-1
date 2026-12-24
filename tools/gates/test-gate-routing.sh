#!/usr/bin/env bash
# Spec 017: each claude/* PR goes to exactly one gate (spec PRs to gate-spec.yml, all others to
# gate-merge.yml). Text checks.
set -euo pipefail

fail() {
  echo "FAIL: $*"
  exit 1
}

# Routing: spec PRs to the spec gate only, everything else to the merge gate only.
grep -q "!contains(github.event.workflow_run.head_branch, '-spec-')" .github/workflows/gate-merge.yml ||
  fail "gate-merge.yml must skip spec PRs"
grep -q " contains(github.event.workflow_run.head_branch, '-spec-')" .github/workflows/gate-spec.yml ||
  fail "gate-spec.yml must run only for spec PRs"

echo "each claude/* PR goes to exactly one gate"
