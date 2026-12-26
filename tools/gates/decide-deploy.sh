#!/usr/bin/env bash
# Decides whether the gatekeeper may start a production deploy (spec 024 AC1 to AC4). Pure: no
# network, no writes.
# Usage: decide-deploy.sh <mode> <facts.json>      (facts from gather-deploy-facts.sh)
# Prints {"action": dispatch|record|human|none, "reasons": [...]}. Exit status is always 0.
set -uo pipefail
# shellcheck source=limits.sh disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/limits.sh"

mode="${1:-}"
facts="${2:-}"

emit() { jq -cn --arg a "$1" --arg r "$2" '{action: $a, reasons: (if $r == "" then [] else [$r] end)}'; exit 0; }

# Human mode reads nothing else (AC2).
[[ "${mode}" == human ]] && emit none "mode is human"
[[ "${mode}" == agent || "${mode}" == shadow ]] || emit human "unknown mode"
[[ -n "${facts}" && -r "${facts}" ]] || emit human "facts file is not readable"

jq -c --arg mode "${mode}" --argjson cap "${DAILY_DEPLOY_CAP}" --arg pattern "${DESTRUCTIVE_SQL_REGEX}" '
  def semver: if type == "string" and test("\\Av[0-9]+\\.[0-9]+\\.[0-9]+\\z")
    then ltrimstr("v") | split(".") | map(tonumber) else null end;
  def human(r): {action: "human", reasons: r};
  . as $f
  | if type != "object" then human(["facts are not a JSON object"]) else
    ( [ (if (.unreadable | type) != "array" then "unreadable list missing"
         elif (.unreadable | length) > 0 then "unreadable: \(.unreadable | join("; "))" else empty end),
        (if (.version | semver) == null then "version is missing or not vX.Y.Z" else empty end),
        (if (.latest_release | semver) == null then "latest release is unknown" else empty end),
        (if (.production_version | semver) == null then "production version is unknown" else empty end),
        (if .ancestor != true and .ancestor != false then "ancestry of production version is unknown" else empty end),
        (if (.staging_success | type) != "boolean" then "staging status is unknown" else empty end),
        (if (.version_deployed | type) != "boolean" then "production history for this version is unknown" else empty end),
        (if (.checks | type) != "array" or any(.checks[]?; type != "object") then "checks on main are unknown" else empty end),
        (if (.required_checks | type) != "array" or (.required_checks | length) == 0 then "required checks are unknown" else empty end),
        (if (.open_incidents | type) != "number" then "open incident count is unknown" else empty end),
        (if (.migrations | type) != "array" or any(.migrations[]?; type != "string") then "migrations are unknown" else empty end),
        (if (.gatekeeper_deploys_24h | type) != "number" then "recent gatekeeper deploys are unknown" else empty end)
      ] ) as $problems
    | if ($problems | length) > 0 then human($problems) else
      ( [
        (if ((.version | semver) as $v | (.production_version | semver) as $p
             | .version == .latest_release and .ancestor == true and ($v > $p))
           then empty else "version \(.version) is not the latest release and newer than production \(.production_version)" end),
        (if .staging_success then empty else "staging deployment has no success status" end),
        ( . as $x | [.required_checks[] | . as $n
            | select(([$x.checks[] | select(.name == $n and .status == "completed" and .conclusion == "success")] | length) == 0)] as $bad
          | if ($bad | length) == 0 then empty else "required checks not successful on main: \($bad | join(", "))" end),
        (if .open_incidents == 0 then empty else "\(.open_incidents) open incident issue(s)" end),
        (if ([.migrations[] | select(test($pattern; "i"))] | length) == 0 then empty
         else "destructive migration since production" end),
        (if .gatekeeper_deploys_24h < $cap then empty else "\(.gatekeeper_deploys_24h) gatekeeper production deploys in 24 hours (cap \($cap))" end),
        (if .version_deployed then "a production deployment of \(.version) already exists" else empty end)
      ] ) as $failed
      | if ($failed | length) > 0 then human($failed)
        else {action: (if $mode == "agent" then "dispatch" else "record" end),
              reasons: ["all conditions hold for \(.version)"]} end
      end
    end' "${facts}" 2>/dev/null || emit human "facts are not valid JSON"
exit 0
