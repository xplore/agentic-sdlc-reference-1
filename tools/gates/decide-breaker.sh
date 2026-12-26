#!/usr/bin/env bash
# Decides whether the circuit breaker should open (spec 024 AC7 to AC9). Pure: no network, no writes.
# Usage: decide-breaker.sh <spec-mode> <merge-mode> <deploy-mode> <facts.json>   (facts from gather-breaker-facts.sh)
# Prints {"trip": bool, "reason": "..."}.
# Exit: 0 for every decision that could be made. 1 when the facts can't be read (AC9.4): trip is
# false then, and the job must fail so the problem shows.
set -uo pipefail

modes=("${1:-}" "${2:-}" "${3:-}")
facts="${4:-}"

say() { jq -cn --argjson t "$1" --arg r "$2" '{trip: $t, reason: $r}'; }
fail() { say false "$1"; exit 1; }

for m in "${modes[@]}"; do
  [[ "${m}" == human || "${m}" == shadow || "${m}" == agent ]] || fail "unknown mode: ${m}"
done
# No autonomy to pause: read nothing (AC9.3).
if [[ "${modes[0]}" == human && "${modes[1]}" == human && "${modes[2]}" == human ]]; then
  say false "all gate modes are human"
  exit 0
fi
[[ -n "${facts}" && -r "${facts}" ]] || fail "facts file is not readable"

out=$(jq -c '
  def ts: if type == "string" then (try fromdateiso8601 catch null) else null end;
  def stop(r): {trip: false, reason: r, error: false};
  def bad(r): {trip: false, reason: r, error: true};
  if type != "object" then bad("facts are not a JSON object")
  # An open issue already pauses everything, so nothing else needs reading (AC9.1).
  elif (.open_paused | type) == "number" and .open_paused > 0 then stop("an autonomy-paused issue is already open")
  elif (.unreadable | type) != "array" then bad("unreadable list missing")
  elif (.unreadable | length) > 0 then bad("unreadable: \(.unreadable | join("; "))")
  elif (.open_paused | type) != "number" then bad("open issue count is unknown")
  elif (.now | ts) == null then bad("current time is unknown")
  elif .last_closed_at != null and (.last_closed_at | ts) == null then bad("closing time is malformed")
  elif (.head_red | type) != "boolean" then bad("state of main is unknown")
  elif (.reverts | type) != "array" or any(.reverts[]?; (.sha | type) != "string" or (.subject | type) != "string" or (.committed_at | ts) == null)
    then bad("reverts are unknown")
  elif .head_red and ((.red_run_oldest | type) != "object" or (.red_run_oldest.sha | type) != "string"
      or (.red_run_oldest.committed_at | ts) == null or (.red_run_oldest.gatekeeper | type) != "boolean")
    then bad("start of the red run is unknown")
  else
    (.now | ts) as $now
    # A person closing an autonomy-paused issue resumes autonomy: older commits never count (AC9.2).
    | (if .last_closed_at == null then 0 else (.last_closed_at | ts) end) as $since
    | [ (if .head_red and .red_run_oldest.gatekeeper
            and ((.red_run_oldest.committed_at | ts) >= $since)
            and ($now - (.red_run_oldest.committed_at | ts)) <= 86400
         then "main is red and the red run began with gatekeeper commit \(.red_run_oldest.sha)" else empty end),
        ( [.reverts[] | select((.committed_at | ts) >= $since)] as $r
          | if ($r | length) >= 2
            then "\($r | length) reverts on main in 7 days: \($r | map("\(.sha) \(.subject)") | join("; "))"
            else empty end )
      ] as $why
    | if ($why | length) > 0 then {trip: true, reason: ($why | join(" | ")), error: false}
      else stop("no trigger holds") end
  end' "${facts}" 2>/dev/null) || fail "facts are not valid JSON"

jq -c '{trip, reason}' <<<"${out}"
[[ "$(jq -r .error <<<"${out}")" == false ]] || exit 1
exit 0
