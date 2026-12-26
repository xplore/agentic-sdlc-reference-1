#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check() evals single-quoted conditions on purpose
# Tests check-deploy-actor.sh (spec 023 AC1). Run from the repo root.
set -uo pipefail

script="$PWD/tools/gates/check-deploy-actor.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

# Stub: the breaker's issue list; closed unless a test changes it.
mkdir "${tmp}/bin"
cat >"${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
[[ -n "${GH_FAIL:-}" ]] && exit 1
cat "${BODY_FILE}"
STUB
chmod +x "${tmp}/bin/gh"
export PATH="${tmp}/bin:${PATH}" BODY_FILE="${tmp}/body.json" GITHUB_REPOSITORY=o/r
echo '[]' >"${BODY_FILE}"

# run <actor> <approvers> <gatekeeper> <mode>; exit code of the script
run() {
  env -u GATE_MODE -u GATE_MODE_DEPLOY ACTOR="$1" PROD_APPROVERS="$2" GATEKEEPER_LOGIN="$3" \
    GATE_MODE_DEPLOY="$4" bash "${script}" 2>/dev/null
}

run gk[bot] "alice,bob" gk[bot] agent;  check "gatekeeper passes in agent mode (AC1)" '[[ $? == 0 ]]'
run gk[bot] "alice,bob" gk[bot] human;  check "gatekeeper fails in human mode (AC1)" '[[ $? == 1 ]]'
run gk[bot] "alice,bob" gk[bot] shadow; check "gatekeeper fails in shadow mode (AC1)" '[[ $? == 1 ]]'
run gk[bot] "alice,bob" gk[bot] "";     check "gatekeeper fails when mode unset (AC1)" '[[ $? == 1 ]]'
run gk[bot] "alice,bob" gk[bot] bogus;  check "gatekeeper fails when mode invalid (AC1)" '[[ $? == 1 ]]'
run gk[bot] "alice,bob" gk[bot] AGENT;  check "mode must be exactly agent (AC1)" '[[ $? == 1 ]]'

for mode in human shadow agent ""; do
  run alice "alice,bob" gk[bot] "${mode}"; check "approver passes in mode '${mode}' (AC1)" '[[ $? == 0 ]]'
done
run bob "alice bob" gk[bot] human; check "space separated approvers work (AC1)" '[[ $? == 0 ]]'

run mallory "alice,bob" gk[bot] agent; check "other actor fails (AC1)" '[[ $? == 1 ]]'
run "" "alice,bob" "" agent;           check "empty actor and empty login never match (AC1)" '[[ $? == 1 ]]'
run "" "alice,bob" gk[bot] agent;      check "empty actor fails (AC1)" '[[ $? == 1 ]]'
run mallory "" "" agent;               check "empty gatekeeper login never matches (AC1)" '[[ $? == 1 ]]'

run README.md "*" gk[bot] agent;       check "approvers are not expanded as file patterns (AC1)" '[[ $? == 1 ]]'

GH_FAIL=1 run gk[bot] alice gk[bot] agent; check "unreadable breaker stops the gatekeeper (AC3)" '[[ $? == 1 ]]'
GH_FAIL=1 run alice alice gk[bot] agent;   check "unreadable breaker does not stop an approver (AC1)" '[[ $? == 0 ]]'
echo '[{"number":5}]' >"${BODY_FILE}"
run gk[bot] alice gk[bot] agent; check "open breaker stops the gatekeeper (AC3)" '[[ $? == 1 ]]'
run alice alice gk[bot] agent;   check "open breaker does not stop an approver (AC1)" '[[ $? == 0 ]]'
echo '[]' >"${BODY_FILE}"

# The global flag applies when no per-gate override is set.
env -u GATE_MODE_DEPLOY ACTOR=gk[bot] PROD_APPROVERS=alice GATEKEEPER_LOGIN=gk[bot] GATE_MODE=agent \
  bash "${script}" 2>/dev/null
check "global GATE_MODE=agent lets the gatekeeper pass (AC1)" '[[ $? == 0 ]]'
env ACTOR=gk[bot] PROD_APPROVERS=alice GATEKEEPER_LOGIN=gk[bot] GATE_MODE=agent GATE_MODE_DEPLOY=human \
  bash "${script}" 2>/dev/null
check "per-gate human override beats global agent (AC1)" '[[ $? == 1 ]]'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all check-deploy-actor cases passed"
