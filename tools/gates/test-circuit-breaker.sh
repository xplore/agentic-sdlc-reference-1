#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check() evals single-quoted conditions on purpose
# Tests circuit-breaker.sh against a stubbed `gh` (spec 023 AC2, AC3). Run from the repo root.
set -uo pipefail

script="$PWD/tools/gates/circuit-breaker.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

check "only read-only gh api calls" \
  '! grep -Eq "(-X|--method)[ =]*(POST|PUT|PATCH|DELETE)|(^|[^a-z])gh (pr|issue|workflow|label) |gh api[^|]* (-f|-F|--field|--raw-field|--input)" "${script}"'

# Stub: prints ${BODY_FILE}, or fails when GH_FAIL is set. Logs the call.
mkdir "${tmp}/bin"
cat >"${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"${GH_LOG}"
[[ -n "${GH_FAIL:-}" ]] && exit 1
case "$*" in
  "api repos/o/r/issues?state=open&labels=autonomy-paused&per_page=100") cat "${BODY_FILE}" ;;
  *) echo "unexpected gh call: $*" >&2; exit 98 ;;
esac
STUB
chmod +x "${tmp}/bin/gh"
export GH_LOG="${tmp}/log" BODY_FILE="${tmp}/body.json"
run() { PATH="${tmp}/bin:${PATH}" bash "${script}" "${1-o/r}" 2>"${tmp}/err"; }

echo '[]' >"${BODY_FILE}"
out=$(run); code=$?
check "no issues reports closed (AC2)" '[[ ${code} == 0 && "${out}" == closed ]]'

echo '[{"number":1}]' >"${BODY_FILE}"
out=$(run); code=$?
check "one issue reports open (AC2)" '[[ ${code} == 0 && "${out}" == open ]]'

echo '[{"number":1},{"number":2},{"number":3}]' >"${BODY_FILE}"
out=$(run); check "many issues report open (AC2)" '[[ "${out}" == open ]]'

echo '[{"number":9,"pull_request":{}}]' >"${BODY_FILE}"
out=$(run); check "a pull request with the label is not an issue (AC2)" '[[ "${out}" == closed ]]'

GH_FAIL=1 run >"${tmp}/o"; code=$?
check "API error fails with no output (AC3)" '[[ ${code} != 0 && ! -s "${tmp}/o" ]]'

echo 'not json' >"${BODY_FILE}"; run >"${tmp}/o"; code=$?
check "malformed JSON fails with no output (AC3)" '[[ ${code} != 0 && ! -s "${tmp}/o" ]]'

echo '{"message":"boom"}' >"${BODY_FILE}"; run >"${tmp}/o"; code=$?
check "non-array response fails with no output (AC3)" '[[ ${code} != 0 && ! -s "${tmp}/o" ]]'

echo '[1,"x"]' >"${BODY_FILE}"; run >"${tmp}/o"; code=$?
check "array of non-objects fails with no output (AC3)" '[[ ${code} != 0 && ! -s "${tmp}/o" ]]'

jq -n '[range(0;100) | {number:., pull_request:{}}]' >"${BODY_FILE}"; run >"${tmp}/o"; code=$?
check "full page without an issue may be truncated, fails (AC3)" '[[ ${code} != 0 && ! -s "${tmp}/o" ]]'

jq -n '[range(0;100) | {number:.}]' >"${BODY_FILE}"
out=$(run); check "full page with issues is still open (AC2)" '[[ "${out}" == open ]]'

echo '[]' >"${BODY_FILE}"; run "" >"${tmp}/o"; code=$?
check "empty repo name fails with no output (AC3)" '[[ ${code} != 0 && ! -s "${tmp}/o" ]]'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all circuit-breaker cases passed"
