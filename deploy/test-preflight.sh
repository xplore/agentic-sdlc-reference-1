#!/usr/bin/env bash
# shellcheck disable=SC2016  # check() evals single-quoted conditions on purpose
# Tests deploy/preflight.sh with a stubbed gh (#91). Run from the repo root.
set -uo pipefail

script="$PWD/deploy/preflight.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

mkdir "${tmp}/bin"
cat >"${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  *"labels=autonomy-paused"*) echo "${PAUSED:-[]}" ;;
  *"git/ref/tags/v1.2.3 "*) echo "commit abc" ;;
  *"git/ref/tags/v2.0.0 "*) echo "tag t1" ;;
  *"git/tags/t1 "*) echo "abc" ;;
  *"git/ref/tags/"*) exit 1 ;;
  *"commits/"*) echo "abc" ;;
  *"deployments?environment=staging&sha=abc"*) echo "${DEPLOYS-11}" ;;
  *"deployments/11/statuses"*) echo "${STAGED:-true}" ;;
  *) echo "unexpected: $*" >&2; exit 98 ;;
esac
STUB
chmod +x "${tmp}/bin/gh"

run() { env PATH="${tmp}/bin:${PATH}" GITHUB_REPOSITORY=o/r PROD_APPROVERS="alice, bob" "$@" "${script}" >"${tmp}/out" 2>&1; }

run TARGET_ENV=production VERSION=v1.2.3 ACTOR=bob
check "valid production request passes" '[[ $? == 0 ]]'
run TARGET_ENV=production VERSION=1.2.3 ACTOR=bob
check "version without v fails, with a hint" '[[ $? != 0 ]] && grep -q "Did you mean v1.2.3" "${tmp}/out"'
run TARGET_ENV=production VERSION=abc ACTOR=bob
check "garbage version fails without a misleading hint" '[[ $? != 0 ]] && ! grep -q "Did you mean" "${tmp}/out"'
run TARGET_ENV=production VERSION=v2.0.0 ACTOR=bob
check "annotated tag is peeled to its commit" '[[ $? == 0 ]]'
run TARGET_ENV=prod VERSION=v1.2.3 ACTOR=bob
check "unknown environment fails" '[[ $? != 0 ]]'
run TARGET_ENV=production VERSION=v1.2.3 ACTOR=mallory
check "non-approver fails for production" '[[ $? != 0 ]] && grep -q "not in PROD_APPROVERS" "${tmp}/out"'
gk=(TARGET_ENV=production VERSION=v1.2.3 ACTOR='gk[bot]' GATEKEEPER_LOGIN='gk[bot]')
run "${gk[@]}" GATE_MODE_DEPLOY=human
check "gatekeeper fails while the deploy gate is human" '[[ $? != 0 ]]'
run "${gk[@]}" GATE_MODE_DEPLOY=agent
check "gatekeeper passes in agent mode" '[[ $? == 0 ]]'
run "${gk[@]}" GATE_MODE_DEPLOY=agent PAUSED='[{"number":1}]'
check "gatekeeper fails while the breaker is open" '[[ $? != 0 ]]'
run TARGET_ENV=production VERSION=v1.2.3 ACTOR=bob PAUSED='[{"number":1}]'
check "an open breaker does not stop an approver" '[[ $? == 0 ]]'
run TARGET_ENV=staging VERSION=v1.2.3 ACTOR=mallory
check "staging needs no approver" '[[ $? == 0 ]]'
run TARGET_ENV=production VERSION=v9.9.9 ACTOR=bob
check "missing tag fails" '[[ $? != 0 ]] && grep -q "No release tag" "${tmp}/out"'
run TARGET_ENV=production VERSION=v1.2.3 ACTOR=bob STAGED=false
check "production without a successful staging deploy fails" '[[ $? != 0 ]] && grep -q "no successful staging" "${tmp}/out"'
run TARGET_ENV=production VERSION=v1.2.3 ACTOR=bob DEPLOYS=
check "production with no staging deploy at all fails" '[[ $? != 0 ]]'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all preflight cases passed"
