#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check() evals single-quoted conditions on purpose
# Tests open-breaker-issue.sh against a stubbed `gh` (spec 024 AC7 to AC9). Run from the repo root.
set -uo pipefail

script="$PWD/tools/gates/open-breaker-issue.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

# Stub: `gh api` serves ${OPEN_BODY} (the open autonomy-paused issues); `gh issue create` is recorded.
mkdir "${tmp}/bin"
cat >"${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"${CALLS_FILE}"
case "$1 $2" in
  "api repos/o/r/issues?state=open&labels=autonomy-paused&per_page=100")
    [[ -n "${API_FAIL:-}" ]] && exit 1
    echo "${OPEN_BODY}" ;;
  "issue create") [[ -n "${CREATE_FAIL:-}" ]] && exit 1; exit 0 ;;
  *) echo "unexpected gh call: $*" >&2; exit 98 ;;
esac
STUB
chmod +x "${tmp}/bin/gh"
export CALLS_FILE="${tmp}/calls"
dec="${tmp}/decision.json"
run() { : >"${CALLS_FILE}"; PATH="${tmp}/bin:${PATH}" bash "${script}" o/r "${1-${dec}}" >"${tmp}/out" 2>"${tmp}/err"; }
creates() { grep -c '^issue create' "${CALLS_FILE}"; }

export OPEN_BODY='[]'
echo '{"trip":true,"reason":"2 reverts on main in 7 days: abc Revert x"}' >"${dec}"
run; code=$?
check "trip opens one issue with both labels and the evidence (AC7, AC8)" \
  '[[ ${code} == 0 && "$(creates)" == 1 ]] && grep -q -- "--label autonomy-paused" "${CALLS_FILE}" && grep -q -- "--label needs-human" "${CALLS_FILE}" && grep -q "2 reverts on main" "${CALLS_FILE}"'

OPEN_BODY='[{"number":7}]' run; code=$?
check "an issue opened meanwhile means no second one (AC9.1)" '[[ ${code} == 0 && "$(creates)" == 0 ]]'

OPEN_BODY='[{"number":7,"pull_request":{}}]' run; code=$?
check "a pull request with the label is not an open breaker" '[[ ${code} == 0 && "$(creates)" == 1 ]]'

API_FAIL=1 run; code=$?
check "an unreadable breaker opens nothing and fails (AC9.4)" '[[ ${code} != 0 && "$(creates)" == 0 ]]'

echo '{"trip":false,"reason":"no trigger holds"}' >"${dec}"
run; code=$?
check "no trip opens nothing and does not even read the breaker (AC7 to AC9)" '[[ ${code} == 0 && ! -s "${CALLS_FILE}" ]]'

echo '{"trip":"true","reason":"x"}' >"${dec}"
run; code=$?
check "a non-boolean trip opens nothing and fails" '[[ ${code} != 0 && ! -s "${CALLS_FILE}" ]]'

: >"${dec}"
run; code=$?
check "an empty decision opens nothing and fails (AC9.4)" '[[ ${code} != 0 && ! -s "${CALLS_FILE}" ]]'

echo '{"trip":true}' >"${dec}"
run; code=$?
check "a trip without a reason opens nothing and fails" '[[ ${code} != 0 && "$(creates)" == 0 ]]'

echo 'not json' >"${dec}"
run; code=$?
check "malformed decision opens nothing and fails (AC9.4)" '[[ ${code} != 0 && ! -s "${CALLS_FILE}" ]]'

run "${tmp}/missing.json"; code=$?
check "missing decision file opens nothing and fails (AC9.4)" '[[ ${code} != 0 && ! -s "${CALLS_FILE}" ]]'

echo '{"trip":true,"reason":"x"}' >"${dec}"
CREATE_FAIL=1 run; code=$?
check "a refused create exits non-zero" '[[ ${code} != 0 ]]'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all open-breaker-issue cases passed"
