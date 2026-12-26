#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check() evals single-quoted conditions on purpose
# Tests rollback-guard.sh against a stubbed `gh` (spec 023 AC6). Run from the repo root.
set -uo pipefail

script="$PWD/tools/gates/rollback-guard.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

check "only read-only gh api calls" \
  '! grep -Eq "(-X|--method)[ =]*(POST|PUT|PATCH|DELETE)|(^|[^a-z])gh (pr|issue|workflow|label) |gh api[^|]* (-f|-F|--field|--raw-field|--input)" "${script}"'

mkdir "${tmp}/bin"
cat >"${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
[[ -n "${GH_FAIL:-}" ]] && exit 1
case "$*" in
  "api repos/o/r/issues?state=all&labels=incident&per_page=100") cat "${BODY_FILE}" ;;
  *) echo "unexpected gh call: $*" >&2; exit 98 ;;
esac
STUB
chmod +x "${tmp}/bin/gh"
export BODY_FILE="${tmp}/body.json"
run() { GITHUB_REPOSITORY=o/r PATH="${tmp}/bin:${PATH}" bash "${script}" "${1-100}" "${2-1}" 2>"${tmp}/err"; }

printf '%s\n' '[{"number":1,"body":"x\n<!-- rollback-for: 100/1 -->\ny"}]' >"${BODY_FILE}"
out=$(run); check "marker for this run and attempt skips (AC6)" '[[ "${out}" == skip ]]'

echo '[{"number":1,"body":"<!-- rollback-for: 100/1 -->"}]' >"${BODY_FILE}"
out=$(run 100 2); check "marker for an earlier attempt still proceeds (AC6)" '[[ "${out}" == proceed ]]'

echo '[{"number":1,"body":"<!-- rollback-for: 1000/1 -->"}]' >"${BODY_FILE}"
out=$(run 100 1); check "a different run id does not match (AC6)" '[[ "${out}" == proceed ]]'

echo '[]' >"${BODY_FILE}"
out=$(run); check "no marker proceeds (AC6)" '[[ "${out}" == proceed ]]'

echo '[{"number":1,"body":null}]' >"${BODY_FILE}"
out=$(run); check "an issue without a body proceeds (AC6)" '[[ "${out}" == proceed ]]'

out=$(GH_FAIL=1 run); code=$?
check "unreadable issues still proceed (AC6)" '[[ ${code} == 0 && "${out}" == proceed ]]'

echo 'not json' >"${BODY_FILE}"
out=$(run); check "malformed JSON still proceeds (AC6)" '[[ "${out}" == proceed ]]'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all rollback-guard cases passed"
