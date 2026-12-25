#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check() evals single-quoted conditions on purpose
# Tests release-commits.sh against a stubbed `gh` (spec 020 AC9). Run from the repo root.
set -uo pipefail
script="$PWD/tools/gates/release-commits.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

mkdir "${tmp}/bin"
cat >"${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"${GH_LOG}"
case "$*" in
  "api repos/o/r/releases?"*) [[ -n "${REL_FAIL:-}" ]] && { echo "gh: boom (HTTP 500)" >&2; exit 1; }; cat "${RELEASES}" ;;
  "api repos/o/r/compare/v1.2.0...abc1234"*) [[ -n "${CMP_FAIL:-}" ]] && { echo "gh: boom (HTTP 404)" >&2; exit 1; }; cat "${COMPARE}" ;;
  *) echo "unexpected gh call: $*" >&2; exit 98 ;;
esac
STUB
chmod +x "${tmp}/bin/gh"
export PATH="${tmp}/bin:${PATH}" GH_LOG="${tmp}/log" RELEASES="${tmp}/rel.json" COMPARE="${tmp}/cmp.json"
run() { : >"${GH_LOG}"; "${script}" o/r abc1234 2>"${tmp}/err"; }
# compare <status> <total> <message>...
compare() {
  local status="$1" total="$2"; shift 2
  local msgs; msgs=$(printf '%s\n' "$@" | jq -R '{commit: {message: .}}' | jq -sc '.')
  jq -nc --arg s "${status}" --argjson t "${total}" --argjson c "${msgs}" '{status: $s, total_commits: $t, commits: $c}' >"${COMPARE}"
}
echo '[{"tag_name":"v1.2.0","draft":false},{"tag_name":"v1.1.0","draft":false}]' >"${RELEASES}"

compare ahead 2 "feat: add due dates" "chore: bump"
out=$(run); code=$?
check "prints the subjects between the latest tag and the sha" '[[ ${code} == 0 && "${out}" == "[\"feat: add due dates\",\"chore: bump\"]" ]]'
check "compares the latest v* tag with the head" 'grep -q "compare/v1.2.0...abc1234" "${GH_LOG}"'
check "only GET calls are made" '! grep -q -- "-X" "${GH_LOG}"'

jq -nc '{status: "ahead", total_commits: 1, commits: [{commit: {message: "fix(api): a\n\nlong body\nmore"}}]}' >"${COMPARE}"
out=$(run)
check "only the first line of each message is kept" '[[ "${out}" == "[\"fix(api): a\"]" ]]'

echo '[{"tag_name":"app-1.0","draft":false},{"tag_name":"v1.2.0","draft":true},{"tag_name":"v1.2.0","draft":false}]' >"${RELEASES}"
compare ahead 1 "feat: x"
out=$(run); code=$?
check "skips non-v* tags and drafts" '[[ ${code} == 0 && "${out}" == "[\"feat: x\"]" ]]'

echo '[{"tag_name":"app-1.0","draft":false}]' >"${RELEASES}"
out=$(run); code=$?
check "no v* tag fails closed" '[[ ${code} != 0 && -z "${out}" ]]'
echo '[]' >"${RELEASES}"
out=$(run); code=$?
check "no releases at all fails closed" '[[ ${code} != 0 && -z "${out}" ]]'
echo 'garbage' >"${RELEASES}"
out=$(run); code=$?
check "malformed releases JSON fails closed" '[[ ${code} != 0 && -z "${out}" ]]'
echo '[{"tag_name":"v1.2.0/../x","draft":false}]' >"${RELEASES}"
out=$(run); code=$?
check "a tag with unexpected characters fails closed" '[[ ${code} != 0 && -z "${out}" ]]'

echo '[{"tag_name":"v1.2.0","draft":false}]' >"${RELEASES}"
out=$(REL_FAIL=1 run); code=$?
check "a releases API error fails closed" '[[ ${code} != 0 && -z "${out}" ]]'
out=$(CMP_FAIL=1 run); code=$?
check "a compare API error fails closed" '[[ ${code} != 0 && -z "${out}" ]]'

for s in identical behind diverged; do
  compare "${s}" 1 "feat: x"
  out=$(run); code=$?
  check "compare status '${s}' fails closed" '[[ ${code} != 0 && -z "${out}" ]]'
done
compare ahead 3 "feat: x" "fix: y"
out=$(run); code=$?
check "total_commits above the returned commits (truncation) fails closed" '[[ ${code} != 0 && -z "${out}" ]]'
compare ahead 2 "feat: x" "fix: y"
out=$(run); code=$?
check "total_commits equal to the returned commits is accepted" '[[ ${code} == 0 ]]'
echo 'garbage' >"${COMPARE}"
out=$(run); code=$?
check "malformed compare JSON fails closed" '[[ ${code} != 0 && -z "${out}" ]]'
echo '{"status":"ahead"}' >"${COMPARE}"
out=$(run); code=$?
check "a compare response without commits fails closed" '[[ ${code} != 0 && -z "${out}" ]]'
out=$("${script}" o/r "not hex" 2>/dev/null); code=$?
check "a non-hex sha is refused" '[[ ${code} != 0 && -z "${out}" ]]'

((failures == 0))
