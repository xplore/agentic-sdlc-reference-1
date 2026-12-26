#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check() evals single-quoted conditions on purpose
# Tests decide-breaker.sh with canned facts (spec 024 AC7 to AC9). Run from the repo root.
set -uo pipefail

script="$PWD/tools/gates/decide-breaker.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

f="${tmp}/facts.json"
now=2026-06-10T12:00:00Z
recent=2026-06-10T08:00:00Z
old=2026-06-08T08:00:00Z
# decide <spec> <merge> <deploy>: reads ${f}; sets out and code.
decide() { out=$(bash "${script}" "${1-agent}" "${2-agent}" "${3-agent}" "${f}" 2>/dev/null); code=$?; }
trip() { jq -r .trip <<<"${out}"; }

# facts <head_red> <gatekeeper> <oldest committed_at> <reverts json> <closed_at json> <open_paused>
facts() {
  local red="$1" gk="$2" at="$3" reverts="$4" closed="$5" paused="$6" oldest=null
  [[ "${red}" == true ]] && oldest="{\"sha\":\"abc123\",\"committed_at\":\"${at}\",\"gatekeeper\":${gk}}"
  cat >"${f}" <<JSON
{"now":"${now}","open_paused":${paused},"last_closed_at":${closed},"head_red":${red},
 "red_run_oldest":${oldest},"reverts":${reverts},"unreadable":[]}
JSON
}
rv() { jq -cn --arg s "$1" --arg t "$2" --arg d "$3" '{sha: $s, subject: $t, committed_at: $d}'; }
two="[$(rv r1 'Revert "a"' "${recent}"),$(rv r2 'revert: b' "${recent}")]"

facts true true "${recent}" '[]' null 0
decide
check "red main begun by a gatekeeper merge trips and names the commit (AC7)" '[[ ${code} == 0 && "$(trip)" == true ]] && grep -q abc123 <<<"$(jq -r .reason <<<"${out}")"'

facts true false "${recent}" '[]' null 0
decide
check "red main begun by a person trips nothing (AC7)" '[[ ${code} == 0 && "$(trip)" == false ]]'

facts true true "${old}" '[]' null 0
decide
check "a red run that began over 24 hours ago trips nothing (AC7)" '[[ ${code} == 0 && "$(trip)" == false ]]'

facts false false "${recent}" '[]' null 0
decide
check "green head trips nothing (AC7)" '[[ ${code} == 0 && "$(trip)" == false ]]'

facts false false "${recent}" "${two}" null 0
decide
check "two reverts trip and name them (AC8)" '[[ ${code} == 0 && "$(trip)" == true ]] && grep -q "r1" <<<"$(jq -r .reason <<<"${out}")"'

facts false false "${recent}" "[$(rv r1 'Revert "a"' "${recent}")]" null 0
decide
check "one revert trips nothing (AC8)" '[[ ${code} == 0 && "$(trip)" == false ]]'

facts true true "${recent}" "${two}" null 1
decide
check "an open autonomy-paused issue means nothing is opened (AC9.1)" '[[ ${code} == 0 && "$(trip)" == false ]]'

facts true true "${recent}" "${two}" '"2026-06-10T10:00:00Z"' 0
decide
check "evidence from before the newest closing does not count (AC9.2)" '[[ ${code} == 0 && "$(trip)" == false ]]'

facts true true "${recent}" '[]' '"2026-06-10T06:00:00Z"' 0
decide
check "evidence after the newest closing still counts (AC9.2)" '[[ ${code} == 0 && "$(trip)" == true ]]'

echo 'not json' >"${f}"
decide human human human
check "all modes human reads nothing, even a broken facts file (AC9.3)" '[[ ${code} == 0 && "$(trip)" == false ]]'
decide
check "unparseable facts: no trip, exit non-zero (AC9.4)" '[[ ${code} != 0 && "$(trip)" == false ]]'

facts true true "${recent}" "${two}" null 0
decide human shadow human
check "one mode other than human still reads the facts (AC9.3)" '[[ "$(trip)" == true ]]'

jq '.unreadable = ["commits of main unreadable"]' "${f}" >"${tmp}/u.json" && mv "${tmp}/u.json" "${f}"
decide
check "unreadable facts: no trip, exit non-zero, reason names it (AC9.4)" '[[ ${code} != 0 && "$(trip)" == false ]] && grep -q "commits of main" <<<"$(jq -r .reason <<<"${out}")"'

facts true true "${recent}" '[]' null 0
jq '.red_run_oldest.gatekeeper = "yes"' "${f}" >"${tmp}/u.json" && mv "${tmp}/u.json" "${f}"
decide
check "a malformed fact is an error, not no trigger (AC9.4)" '[[ ${code} != 0 && "$(trip)" == false ]]'

facts true true "${recent}" '[]' null 0
jq 'del(.reverts)' "${f}" >"${tmp}/u.json" && mv "${tmp}/u.json" "${f}"
decide
check "a missing field is an error (AC9.4)" '[[ ${code} != 0 && "$(trip)" == false ]]'

decide bogus agent agent
check "an unknown mode is an error (AC9.4)" '[[ ${code} != 0 && "$(trip)" == false ]]'

out=$(bash "${script}" agent agent agent "${tmp}/missing.json" 2>/dev/null); code=$?
check "a missing facts file is an error (AC9.4)" '[[ ${code} != 0 && "$(trip)" == false ]]'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all decide-breaker cases passed"
