#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check() evals single-quoted conditions on purpose
# Tests dispatch-deploy.sh against a stubbed `gh` (spec 024 AC6). Run from the repo root.
set -uo pipefail

script="$PWD/tools/gates/dispatch-deploy.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

mkdir "${tmp}/bin"
cat >"${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"${CALLS_FILE}"
if [[ -n "${GH_FAIL:-}" ]]; then echo "HTTP 403: Resource not accessible by integration" >&2; exit 1; fi
exit 0
STUB
chmod +x "${tmp}/bin/gh"
export CALLS_FILE="${tmp}/calls"
dec="${tmp}/decision.json"
run() { : >"${CALLS_FILE}"; GITHUB_REPOSITORY=o/r PATH="${tmp}/bin:${PATH}" bash "${script}" "$@" >"${tmp}/out" 2>"${tmp}/err"; }
calls() { wc -l <"${CALLS_FILE}" | tr -d ' '; }

echo '{"action":"dispatch","reasons":["all conditions hold for v1.2.4"]}' >"${dec}"
run v1.2.4 "${dec}"; code=$?
check "dispatch starts deploy.yml on main with environment and version (AC6)" \
  '[[ ${code} == 0 && "$(calls)" == 1 ]] && grep -Fq "api -X POST repos/o/r/actions/workflows/deploy.yml/dispatches -f ref=main -f inputs[environment]=production -f inputs[version]=v1.2.4" "${CALLS_FILE}"'

for action in record human none; do
  printf '{"action":"%s","reasons":["because"]}\n' "${action}" >"${dec}"
  run v1.2.4 "${dec}"; code=$?
  check "${action} starts nothing, exits 0 and prints the reasons (AC6)" \
    '[[ ${code} == 0 && "$(calls)" == 0 ]] && grep -q because "${tmp}/out"'
done

echo '{"action":"Dispatch"}' >"${dec}"
run v1.2.4 "${dec}"; code=$?
check "action must be exactly dispatch (AC6)" '[[ "$(calls)" == 0 ]]'

echo '{"action":["dispatch"]}' >"${dec}"
run v1.2.4 "${dec}"; code=$?
check "a non-string action starts nothing and fails (AC6)" '[[ ${code} != 0 && "$(calls)" == 0 ]]'

echo 'not json' >"${dec}"
run v1.2.4 "${dec}"; code=$?
check "malformed decision starts nothing and fails (AC6)" '[[ ${code} != 0 && "$(calls)" == 0 ]]'

run v1.2.4 "${tmp}/missing.json"; code=$?
check "missing decision file starts nothing and fails (AC6)" '[[ ${code} != 0 && "$(calls)" == 0 ]]'

echo '{"action":"dispatch"}' >"${dec}"
n=0
for bad in "" v1.2 1.2.4 v1.2.4-rc1 "v1.2.4 " $'v1.2.4\n' "v1.2.4;x"; do
  n=$((n + 1))
  run "${bad}" "${dec}"; code=$?
  check "bad version number ${n} starts nothing and fails (AC6)" '[[ ${code} != 0 && "$(calls)" == 0 ]]'
done

GH_FAIL=1 run v1.2.4 "${dec}"; code=$?
check "a refused dispatch exits non-zero and names actions: write (AC6)" \
  '[[ ${code} != 0 ]] && grep -Fq "actions: write" "${tmp}/err"'

check "the script has no other write calls" '! grep -Eq "gh (pr|issue|workflow|label) " "${script}"'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all dispatch-deploy cases passed"
