#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check() evals single-quoted conditions on purpose
# Tests count-autonomous-merges.sh against a stubbed `gh` (spec 020 AC1, AC2). Run from the repo root.
set -uo pipefail

script="$PWD/tools/gates/count-autonomous-merges.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

check "only read-only gh api calls (AC2)" \
  '! grep -Eq "(-X|--method)[ =]*(POST|PUT|PATCH|DELETE)|(^|[^a-z])gh (pr|issue|workflow|label) |gh api[^|]* (-f|-F|--field|--raw-field|--input)" "${script}"'

# Stub: list pages come from ${D}/page-<n>.json, details from ${D}/pr-<n>.json (merged_by login).
mkdir "${tmp}/bin"
cat >"${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"${GH_LOG}"
args="$*"
case "${args}" in
  *"--method"* | *"-X "* | *" -f "*) exit 99 ;;
  "api repos/o/r/pulls?state=closed&base=main&sort=updated&direction=desc&per_page=100&page="*)
    f="${D}/page-${args##*page=}.json"; [[ -f "${f}" ]] && cat "${f}" || echo '[]' ;;
  "api repos/o/r/pulls/"*) f="${D}/pr-${args##*/}.json"; [[ -f "${f}" ]] && cat "${f}" || exit 1 ;;
  *) echo "unexpected gh call: $*" >&2; exit 98 ;;
esac
STUB
chmod +x "${tmp}/bin/gh"
export GH_LOG="${tmp}/log" COUNT_NOW_EPOCH=1798200000   # 2026-12-25T12:00:00Z
IN="2026-12-25T06:00:00Z" OLD="2026-12-20T06:00:00Z"

# pr <n> <merged_at|null> <updated_at> [label...]
pr() { local n=$1 m=$2 u=$3; shift 3
  jq -n --argjson n "${n}" --arg m "${m}" --arg u "${u}" --args '{number:$n, merged_at:(if $m=="null" then null else $m end), updated_at:$u, labels:[$ARGS.positional[]|{name:.}]}' "$@"; }
detail() { echo "{\"merged_by\":{\"login\":\"$2\"}}" >"${D}/pr-$1.json"; }
fresh() { D="${tmp}/d$((++seq))"; mkdir -p "${D}"; export D; : >"${GH_LOG}"; }
run() { PATH="${tmp}/bin:${PATH}" GATEKEEPER_LOGIN="${LOGIN-gk[bot]}" "${script}" o/r 2>"${tmp}/err"; }
seq=0

fresh
jq -s . <(pr 1 "${IN}" "${IN}") <(pr 2 "${IN}" "${IN}") <(pr 3 "${IN}" "${IN}" gate:auto) <(pr 4 "${IN}" "${IN}" gate:auto) \
  <(pr 5 null "${IN}") <(pr 6 "${OLD}" "${IN}") >"${D}/page-1.json"
detail 1 "gk[bot]"; detail 2 "human"; detail 4 "gk[bot]"
out=$(run); code=$?
check "login-only, label-only and both counted once; human and unmerged not (AC1)" '[[ ${code} == 0 && "${out}" == 3 ]]'
check "details read only for in-window PRs without the label (AC2)" \
  '[[ "$(grep -c "pulls/[0-9]" "${GH_LOG}")" == 2 ]] && ! grep -q "pulls/6\|pulls/5\|pulls/3" "${GH_LOG}"'

fresh; echo '[]' >"${D}/page-1.json"
out=$(run); check "no merges counts 0 (AC1)" '[[ "${out}" == 0 ]]'

fresh; LOGIN="" run >"${tmp}/o"; code=$?
check "empty GATEKEEPER_LOGIN fails closed with no output (AC2)" '[[ ${code} != 0 && ! -s "${tmp}/o" ]]'

fresh; echo 'not json' >"${D}/page-1.json"; run >"${tmp}/o"; code=$?
check "malformed JSON fails closed (AC2)" '[[ ${code} != 0 && ! -s "${tmp}/o" ]]'

fresh; echo '{"message":"boom"}' >"${D}/page-1.json"; run >"${tmp}/o"; code=$?
check "non-array response fails closed (AC2)" '[[ ${code} != 0 && ! -s "${tmp}/o" ]]'

fresh; jq -n --arg m "${IN}" '[{number:1,merged_at:$m,updated_at:$m,labels:[]}]' >"${D}/page-1.json"
run >"${tmp}/o"; code=$?
check "detail read error fails closed (AC2)" '[[ ${code} != 0 && ! -s "${tmp}/o" ]]'

# full page builders
full_page() { # <start> <merged_at> <updated_at> [label]: 100 PRs numbered start..start+99
  jq -n --argjson s "$1" --arg m "$2" --arg u "$3" --arg l "${4:-}" \
    '[range($s; $s+100) | {number:., merged_at:(if $m=="null" then null else $m end), updated_at:$u, labels:(if $l=="" then [] else [{name:$l}] end)}]'; }

fresh; full_page 1000 null "${OLD}" >"${D}/page-1.json"
out=$(run); code=$?
check "full page entirely older than the window is complete, no more pages (AC2)" \
  '[[ ${code} == 0 && "${out}" == 0 && "$(grep -c "pulls?" "${GH_LOG}")" == 1 ]]'

fresh; full_page 1000 null "${IN}" >"${D}/page-1.json"; full_page 2000 "${IN}" "${IN}" gate:auto | jq '.[:3]' >"${D}/page-2.json"
out=$(run); code=$?
check "full page inside the window reads the next page (AC2)" \
  '[[ ${code} == 0 && "${out}" == 3 && "$(grep -c "pulls?" "${GH_LOG}")" == 2 ]]'

fresh; for p in 1 2 3 4 5; do full_page $((p * 1000)) null "${IN}" >"${D}/page-${p}.json"; done
run >"${tmp}/o"; code=$?
check "5 full pages inside the window fail closed (AC2)" '[[ ${code} != 0 && ! -s "${tmp}/o" ]]'

fresh; full_page 1 "${IN}" "${OLD}" gate:auto | jq 'map(.updated_at = "2026-12-24T13:00:00Z")' >"${D}/page-1.json"
out=$(run); code=$?
check "100 label-matched merges need no detail reads (AC1)" '[[ ${code} == 0 && "${out}" == 100 && "$(grep -c "pulls/[0-9]" "${GH_LOG}")" == 0 ]]'

fresh; full_page 1 "${IN}" "${IN}" | jq '.[:51]' >"${D}/page-1.json"
for n in $(seq 1 51); do detail "${n}" "gk[bot]"; done
run >"${tmp}/o"; code=$?
check "51 in-window candidates needing detail reads fail closed (AC2)" '[[ ${code} != 0 && ! -s "${tmp}/o" ]]'

fresh; full_page 1 "${IN}" "${IN}" | jq '.[:50]' >"${D}/page-1.json"
for n in $(seq 1 50); do detail "${n}" "gk[bot]"; done
out=$(run); check "50 detail reads are allowed (AC2)" '[[ "${out}" == 50 ]]'

fresh; jq -s . <(pr 1 "${IN}" "${IN}") >"${D}/page-1.json"; detail 1 "gk[bot]"
jq -s . <(pr 1 "${IN}" "${IN}") >"${D}/page-2.json"
out=$(run); check "a PR seen twice across pages counts once (AC1)" '[[ "${out}" == 1 ]]'

# A label entry that is a string makes the candidate filter fail; it must not undercount silently.
fresh; jq -n --arg m "${IN}" '[{number:1,merged_at:$m,updated_at:$m,labels:["gate:auto"]}]' >"${D}/page-1.json"
run >"${tmp}/o"; code=$?
check "candidate filter failure fails closed with no output (AC2)" '[[ ${code} != 0 && ! -s "${tmp}/o" ]]'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all count-autonomous-merges cases passed"
