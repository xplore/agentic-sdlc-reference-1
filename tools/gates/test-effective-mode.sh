#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check() evals single-quoted conditions on purpose
# Tests effective-mode.sh against a stubbed `gh` (spec 023 AC3). Run from the repo root.
set -uo pipefail

script="$PWD/tools/gates/effective-mode.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

mkdir "${tmp}/bin"
cat >"${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"${GH_LOG}"
[[ -n "${GH_FAIL:-}" ]] && exit 1
cat "${BODY_FILE}"
STUB
chmod +x "${tmp}/bin/gh"
export GH_LOG="${tmp}/log" BODY_FILE="${tmp}/body.json"
: >"${GH_LOG}"

# run <gate> <flag-env...>: effective mode on stdout
run() {
  local gate=$1; shift
  env -u GATE_MODE -u GATE_MODE_SPEC -u GATE_MODE_MERGE -u GATE_MODE_DEPLOY -u GH_FAIL \
    PATH="${tmp}/bin:${PATH}" GITHUB_REPOSITORY="${REPO-o/r}" "$@" bash "${script}" "${gate}" 2>"${tmp}/err"
}

echo '[]' >"${BODY_FILE}"
for gate in spec merge deploy; do
  out=$(run "${gate}" "GATE_MODE_${gate^^}=agent"); check "closed breaker keeps ${gate}=agent (AC3)" '[[ "${out}" == agent ]]'
  out=$(run "${gate}" GATE_MODE=shadow); check "closed breaker keeps ${gate}=shadow via global (AC3)" '[[ "${out}" == shadow ]]'
done
out=$(run deploy); check "unset flag is human (AC3)" '[[ "${out}" == human ]]'

echo '[{"number":5}]' >"${BODY_FILE}"
for gate in spec merge deploy; do
  out=$(run "${gate}" GATE_MODE=agent); check "open breaker makes ${gate} human (AC3)" '[[ "${out}" == human ]]'
done
out=$(run merge GATE_MODE=shadow); check "open breaker makes shadow human (AC3)" '[[ "${out}" == human ]]'
check "reason is logged when breaker open (AC3)" 'grep -q "breaker is open" "${tmp}/err"'

out=$(run deploy GATE_MODE=agent GH_FAIL=1); check "API error gives human (AC3)" '[[ "${out}" == human ]]'
check "reason is logged when unreadable (AC3)" 'grep -q "unreadable" "${tmp}/err"'

echo 'not json' >"${BODY_FILE}"
out=$(run deploy GATE_MODE=agent); check "malformed JSON gives human (AC3)" '[[ "${out}" == human ]]'

jq -n '[range(0;100) | {number:., pull_request:{}}]' >"${BODY_FILE}"
out=$(run deploy GATE_MODE=agent); check "full page that may be truncated gives human (AC3)" '[[ "${out}" == human ]]'

echo '[]' >"${BODY_FILE}"
out=$(REPO="" run deploy GATE_MODE=agent); check "empty repo name gives human (AC3)" '[[ "${out}" == human ]]'

out=$(run deploy GATE_MODE=bogus); check "invalid flag gives human (AC3)" '[[ "${out}" == human ]]'
check "invalid flag reason is logged (AC3)" 'grep -q "flag invalid" "${tmp}/err"'
out=$(run spec GATE_MODE=agent GATE_MODE_SPEC=nope); check "invalid override gives human (AC3)" '[[ "${out}" == human ]]'

: >"${GH_LOG}"; run deploy GATE_MODE=human >/dev/null
check "human flag needs no breaker read" '[[ ! -s "${GH_LOG}" ]]'

run bogus >/dev/null; code=$?
check "unknown gate is an error" '[[ ${code} == 2 ]]'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all effective-mode cases passed"
