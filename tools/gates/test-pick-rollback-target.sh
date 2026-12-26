#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check() evals single-quoted conditions on purpose
# Tests pick-rollback-target.sh against a stubbed `gh` (spec 023 AC4, AC5). Run from the repo root.
set -uo pipefail

script="$PWD/tools/gates/pick-rollback-target.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

check "only read-only gh api calls" \
  '! grep -Eq "(-X|--method)[ =]*(POST|PUT|PATCH|DELETE)|(^|[^a-z])gh (pr|issue|workflow|label) |gh api[^|]* (-f|-F|--field|--raw-field|--input)" "${script}"'

# Stub: deployments from ${DEPLOYMENTS}; statuses of id N from ${tmp}/status-N.json (missing = API error).
mkdir "${tmp}/bin"
cat >"${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  "api repos/o/r/deployments?environment=production&per_page=100")
    [[ -n "${GH_FAIL:-}" ]] && exit 1
    cat "${DEPLOYMENTS}" ;;
  "api repos/o/r/deployments/"*"/statuses?per_page=100")
    id="${2#repos/o/r/deployments/}"; id="${id%%/*}"
    cat "${STATUS_DIR}/status-${id}.json" || exit 1 ;;
  *) echo "unexpected gh call: $*" >&2; exit 98 ;;
esac
STUB
chmod +x "${tmp}/bin/gh"
export DEPLOYMENTS="${tmp}/deployments.json" STATUS_DIR="${tmp}"
run() { GITHUB_REPOSITORY="${REPO-o/r}" PATH="${tmp}/bin:${PATH}" bash "${script}" "${1-v1.2.0}" 2>"${tmp}/err"; }
status() { echo "$2" >"${tmp}/status-$1.json"; }

cat >"${DEPLOYMENTS}" <<'JSON'
[{"id":4,"description":"v1.2.0"},
 {"id":3,"description":"v1.1.0"},
 {"id":2,"description":"v1.0.0"}]
JSON
status 4 '[{"state":"success"}]'
status 3 '[{"state":"inactive"},{"state":"success"}]'
status 2 '[{"state":"success"}]'
out=$(run); code=$?
check "newest non-failed version with success wins; failed version excluded (AC4)" '[[ ${code} == 0 && "${out}" == v1.1.0 ]]'

status 3 '[{"state":"inactive"},{"state":"success"},{"state":"inactive"}]'
out=$(run)
check "a later inactive does not count against a success (AC4)" '[[ "${out}" == v1.1.0 ]]'

status 3 '[{"state":"failure"},{"state":"inactive"}]'
out=$(run)
check "a deployment without success is skipped (AC4)" '[[ "${out}" == v1.0.0 ]]'

status 2 '[{"state":"error"}]'
out=$(run); code=$?
check "only failures gives no target and exit 0 (AC5)" '[[ ${code} == 0 && -z "${out}" ]]'

cat >"${DEPLOYMENTS}" <<'JSON'
[{"id":6,"description":"production"},
 {"id":5,"description":null},
 {"id":4,"description":"v1.2.0"},
 {"id":3,"description":"v1.1"},
 {"id":2,"description":"v1.0.0-rc1"},
 {"id":8,"description":"v1.0.0\n"},
 {"id":7,"description":"other\nv1.0.0"},
 {"id":1,"description":"xv1.0.0"}]
JSON
for i in 1 2 3 4 5 6 7 8; do status "${i}" '[{"state":"success"}]'; done
out=$(run); code=$?
check "missing or malformed descriptions are ignored (AC4, AC5)" '[[ ${code} == 0 && -z "${out}" ]]'

echo '[]' >"${DEPLOYMENTS}"
out=$(run); code=$?
check "no deployments gives no target (AC5)" '[[ ${code} == 0 && -z "${out}" ]]'

GH_FAIL=1 run >"${tmp}/o"; code=$?
check "API error exits non-zero with no output" '[[ ${code} != 0 && ! -s "${tmp}/o" ]]'

echo 'not json' >"${DEPLOYMENTS}"; run >"${tmp}/o"; code=$?
check "malformed deployments JSON exits non-zero" '[[ ${code} != 0 && ! -s "${tmp}/o" ]]'

echo '[{"id":7,"description":"v0.9.0"}]' >"${DEPLOYMENTS}"; rm -f "${tmp}/status-7.json"
run >"${tmp}/o"; code=$?
check "unreadable statuses exit non-zero" '[[ ${code} != 0 && ! -s "${tmp}/o" ]]'

run "" >"${tmp}/o"; code=$?
check "empty failed version exits non-zero" '[[ ${code} != 0 ]]'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all pick-rollback-target cases passed"
