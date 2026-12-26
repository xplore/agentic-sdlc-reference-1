#!/usr/bin/env bash
# Tests tools/ops/failed-checks.sh against a fake `gh`. Run from the repo root.
set -uo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
mkdir "${tmp}/bin"
cat >"${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
run() { echo "{\"id\":1,\"name\":\"$1\",\"status\":\"$2\",\"conclusion\":$3}"; }
case "$2" in
  *"/commits?sha=main"*) echo "${COMMITS}" ;;
  */commits/new/*) echo "{\"check_runs\":[$(run CI completed '"success"'),$(run Sonar in_progress null),$(run Fixed completed '"success"'),$(run Skip completed '"skipped"'),$(run Broke completed '"failure"')]}" ;;
  */commits/old/*) [[ -n "${OLD_FAILS:-}" ]] && exit 1
    echo "{\"check_runs\":[$(run CI completed '"failure"'),$(run Sonar completed '"failure"'),$(run Fixed completed '"failure"'),$(run Skip completed '"timed_out"'),$(run Broke completed '"success"')]}" ;;
esac
STUB
chmod +x "${tmp}/bin/gh"
export PATH="${tmp}/bin:${PATH}" COMMITS='[{"sha":"new"},{"sha":"old"}]'
out=$(bash tools/ops/failed-checks.sh o/r) || fail "exit $?"
got=$(jq -r '[.[] | "\(.name)@\(.sha)"] | sort | join(" ")' <<<"${out}")
# Sonar still runs on the new commit and Skip was skipped there, so their older failures count.
[[ "${got}" == "Broke@new Skip@old Sonar@old" ]] || fail "got: ${got}"
out=$(OLD_FAILS=1 bash tools/ops/failed-checks.sh o/r) && fail "an unreadable commit must fail"
[[ -z "${out}" ]] || fail "nothing may be printed when a commit can't be read"
for bad in '[]' '{"message":"no"}' ''; do
  COMMITS="${bad}" bash tools/ops/failed-checks.sh o/r >/dev/null && fail "commits '${bad}' must fail"
done
echo "failed checks on main are found"
