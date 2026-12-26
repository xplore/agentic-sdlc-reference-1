#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check() evals single-quoted conditions on purpose
# Tests render-incident.sh with a stubbed `git` (spec 023 AC7 to AC9). Run from the repo root.
set -uo pipefail

script="$PWD/tools/gates/render-incident.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

mkdir "${tmp}/bin"
cat >"${tmp}/bin/git" <<'STUB'
#!/usr/bin/env bash
[[ -n "${GIT_FAIL:-}" ]] && exit 128
case "$*" in
  "diff --name-only --no-renames --diff-filter=A v1.1.0 v1.2.0 -- app/src/main/resources/db/migration/") cat "${DIFF_FILE}" ;;
  *) echo "unexpected git call: $*" >&2; exit 98 ;;
esac
STUB
chmod +x "${tmp}/bin/git"
export DIFF_FILE="${tmp}/diff.txt"
: >"${DIFF_FILE}"

render() {
  PATH="${tmp}/bin:${PATH}" RUN_ID=100 RUN_ATTEMPT=2 RUN_URL=https://example.test/run/100 \
    FAILED_VERSION=v1.2.0 TARGET_VERSION="${TARGET-v1.1.0}" ROLLBACK_RESULT="${RESULT-success}" \
    ACTOR="${ACTOR-alice}" GATEKEEPER_LOGIN="${GK-bot}" bash "${script}" "$1"
}

body=$(render body)
check "body has the marker for run and attempt (AC7)" '[[ "${body}" == *"<!-- rollback-for: 100/2 -->"* ]]'
check "body has failed version, target, result and run link (AC7)" \
  '[[ "${body}" == *"Failed version: v1.2.0"* && "${body}" == *"Target version: v1.1.0"* && "${body}" == *"Rollback result: success"* && "${body}" == *"https://example.test/run/100"* ]]'
check "no migrations means no database warning (AC8)" '[[ "${body}" != *"not reverted"* ]]'

printf 'app/src/main/resources/db/migration/V7__a.sql\napp/src/main/resources/db/migration/V8__b.sql\n' >"${DIFF_FILE}"
body=$(render body)
check "added migrations are listed with a database warning (AC8)" \
  '[[ "${body}" == *"V7__a.sql"* && "${body}" == *"V8__b.sql"* && "${body}" == *"database was not reverted"* ]]'

body=$(GIT_FAIL=1 render body)
check "an unreadable migration diff is reported, not hidden (AC8)" \
  '[[ "${body}" == *"Could not compare the database migrations"* && "${body}" == *"rollback-for: 100/2"* ]]'

body=$(TARGET="" RESULT="no target" render body)
check "no target says none and skips the migration list (AC5, AC7)" \
  '[[ "${body}" == *"Target version: none"* && "${body}" != *"V7__a.sql"* && "${body}" == *"Rollback result: no target"* ]]'

check "unset TARGET_ENV says production (AC10)" '[[ "${body}" == *"Production deploy failed its smoke test."* ]]'
body=$(TARGET_ENV=staging render body)
check "staging says staging first line after the marker (AC10)" \
  '[[ "$(sed -n 3p <<<"${body}")" == "Staging deploy failed its smoke test." ]]'
body=$(TARGET_ENV=production render body)
check "production keeps today'"'"'s text (AC10)" '[[ "$(sed -n 3p <<<"${body}")" == "Production deploy failed its smoke test." ]]'

labels=$(render labels | paste -sd, -)
check "other actor gets incident and needs-human only (AC7, AC9)" '[[ "${labels}" == "incident,needs-human" ]]'

labels=$(ACTOR=bot render labels | paste -sd, -)
check "gatekeeper actor also gets autonomy-paused (AC9)" '[[ "${labels}" == "incident,needs-human,autonomy-paused" ]]'

labels=$(ACTOR="" GK="" render labels | paste -sd, -)
check "empty gatekeeper login never matches an empty actor (AC9)" '[[ "${labels}" == "incident,needs-human" ]]'

labels=$(GK="" render labels | paste -sd, -)
check "empty gatekeeper login never matches (AC9)" '[[ "${labels}" == "incident,needs-human" ]]'

render bogus 2>/dev/null; code=$?
check "unknown mode exits non-zero" '[[ ${code} != 0 ]]'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all render-incident cases passed"
