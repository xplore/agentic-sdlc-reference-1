#!/usr/bin/env bash
# Spec 015 AC8: the Gatekeeper check workflow stays read-only. A text check, run in CI.
set -euo pipefail

wf=".github/workflows/gatekeeper-check.yml"
fail() {
  echo "FAIL: $*"
  exit 1
}

grep -qE '^on:$' "${wf}" || fail "missing trigger block"
[[ "$(sed -n '/^on:/,/^[a-z]/p' "${wf}" | grep -cE '^  [a-z_]+:')" == 1 ]] || fail "only workflow_dispatch may trigger it"
grep -qE '^  workflow_dispatch:' "${wf}" || fail "must be workflow_dispatch"
perms=$(sed -n '/^permissions:/,/^[a-z]/p' "${wf}" | grep -oE '^  [a-z-]+: *[a-z]+' | tr -d ' ' | sort | paste -sd, -)
[[ "${perms}" == "contents:read,issues:read" ]] || fail "GITHUB_TOKEN must have exactly contents: read and issues: read (the circuit breaker), got ${perms}"
grep -qE '^ +permissions:' "${wf}" && fail "no job may set its own permissions"
if grep -nE 'permission-[a-z-]+: *write' "${wf}"; then fail "the app token must be read-only"; fi
if grep -niE -- '(-X|--method) *(POST|PUT|PATCH|DELETE)|gh (pr|issue|label|release|workflow|run) |gh api [^|]*-[fF] ' "${wf}"; then
  fail "write call found"
fi
if grep -nE 'echo[^|]*steps\.app\.outputs\.token|::add-mask::' "${wf}"; then fail "the token must never be printed"; fi
echo "gatekeeper-check is read-only"
