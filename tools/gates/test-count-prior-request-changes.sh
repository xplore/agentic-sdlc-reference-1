#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check() evals single-quoted conditions on purpose
# Tests count-prior-request-changes.sh against a stubbed `gh` (spec 020 AC7). Run from the repo root.
set -uo pipefail
script="$PWD/tools/gates/count-prior-request-changes.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

mkdir "${tmp}/bin"
cat >"${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"${GH_LOG}"
[[ -n "${GH_FAIL:-}" ]] && { echo "gh: boom (HTTP 500)" >&2; exit 1; }
case "$*" in
  "api repos/o/r/issues/5/comments?per_page=100&page=1") cat "${PAGE1}" ;;
  "api repos/o/r/issues/5/comments?per_page=100&page=2") cat "${PAGE2:-/dev/null}" ;;
  *) echo "unexpected gh call: $*" >&2; exit 98 ;;
esac
STUB
chmod +x "${tmp}/bin/gh"
export PATH="${tmp}/bin:${PATH}" GH_LOG="${tmp}/log" PAGE1="${tmp}/p1.json" PAGE2="${tmp}/p2.json" GATEKEEPER_LOGIN="gk[bot]"
marker='<!-- gate-request-changes -->'
# comment <login> <body>
comment() { jq -nc --arg l "$1" --arg b "$2" '{user: {login: $l}, body: $b}'; }
page() { jq -sc '.'; }
run() { : >"${GH_LOG}"; "${script}" o/r 5 2>"${tmp}/err"; }

mine=$(comment "gk[bot]" "${marker}
@claude fix it")
{ comment alice "hello"; comment "gk[bot]" "Gate decision (agent)"; } | page >"${PAGE1}"
out=$(run); code=$?
check "0 prior: prints 0" '[[ ${code} == 0 && "${out}" == 0 ]]'
{ echo "${mine}"; comment alice "hello"; } | page >"${PAGE1}"
out=$(run); code=$?
check "1 prior: prints 1" '[[ ${code} == 0 && "${out}" == 1 ]]'
{ echo "${mine}"; echo "${mine}"; } | page >"${PAGE1}"
out=$(run); code=$?
check "2 prior: prints 2" '[[ ${code} == 0 && "${out}" == 2 ]]'
{ echo "${mine}"; echo "${mine}"; echo "${mine}"; } | page >"${PAGE1}"
out=$(run); code=$?
check "3 prior: prints 3" '[[ ${code} == 0 && "${out}" == 3 ]]'
echo '[]' >"${PAGE1}"
out=$(run); code=$?
check "no comments: prints 0" '[[ ${code} == 0 && "${out}" == 0 ]]'

{ comment alice "${marker}
@claude spoofed"; } | page >"${PAGE1}"
out=$(run); code=$?
check "marker by another author is not counted" '[[ ${code} == 0 && "${out}" == 0 ]]'
{ comment "gk[bot]" "just a comment"; } | page >"${PAGE1}"
out=$(run); code=$?
check "no marker is not counted" '[[ ${code} == 0 && "${out}" == 0 ]]'
{ comment "gk[bot]" "text first ${marker}"; comment "gk[bot]" " ${marker}"; comment "gk[bot]" "line one
${marker}"; } | page >"${PAGE1}"
out=$(run); code=$?
check "marker in the middle of a body (or after a space) is not counted" '[[ ${code} == 0 && "${out}" == 0 ]]'
{ comment "gk" "${marker}"; comment "GK[bot]" "${marker}"; } | page >"${PAGE1}"
out=$(run); code=$?
check "login must match exactly" '[[ ${code} == 0 && "${out}" == 0 ]]'

# Second page: a full first page (100) forces another GET.
{ for _ in $(seq 100); do comment alice "noise"; done; } | page >"${PAGE1}"
{ echo "${mine}"; echo "${mine}"; } | page >"${PAGE2}"
out=$(run); code=$?
check "the second page is read and counted" '[[ ${code} == 0 && "${out}" == 2 && "$(grep -c "page=2" "${GH_LOG}")" == 1 ]]'
{ echo "${mine}"; for _ in $(seq 98); do comment alice "noise"; done; } | page >"${PAGE1}"
out=$(run); code=$?
check "a short first page stops without reading page 2" '[[ ${code} == 0 && "${out}" == 1 && "$(grep -c "page=2" "${GH_LOG}")" == 0 ]]'
echo 'garbage' >"${PAGE2}"
{ for _ in $(seq 100); do comment alice "noise"; done; } | page >"${PAGE1}"
out=$(run); code=$?
check "malformed JSON on page 2 fails closed" '[[ ${code} != 0 && -z "${out}" ]]'

echo 'garbage' >"${PAGE1}"
out=$(run); code=$?
check "malformed JSON fails closed" '[[ ${code} != 0 && -z "${out}" ]]'
echo '{"message":"Not Found"}' >"${PAGE1}"
out=$(run); code=$?
check "a non-array response fails closed" '[[ ${code} != 0 && -z "${out}" ]]'
echo '["text", 5]' >"${PAGE1}"
out=$(run); code=$?
check "non-object elements fail closed or count zero, never crash into a count" '[[ ${code} != 0 || "${out}" == 0 ]]'
echo '[]' >"${PAGE1}"
out=$(GH_FAIL=1 run); code=$?
check "an API error fails closed" '[[ ${code} != 0 && -z "${out}" ]]'
out=$(GATEKEEPER_LOGIN="" run); code=$?
check "an empty login fails closed without an API call" '[[ ${code} != 0 && -z "${out}" && ! -s "${GH_LOG}" ]]'
out=$(env -u GATEKEEPER_LOGIN "${script}" o/r 5 2>/dev/null); code=$?
check "an unset login fails closed" '[[ ${code} != 0 && -z "${out}" ]]'
check "only GET calls are made" '! grep -q -- "-X" "${GH_LOG}"'

((failures == 0))
