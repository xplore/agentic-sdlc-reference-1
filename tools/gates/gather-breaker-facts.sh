#!/usr/bin/env bash
# Builds the facts JSON for decide-breaker.sh (spec 024 AC7 to AC9). Read-only: only `gh api` GETs.
# Usage: GH_TOKEN=... GATEKEEPER_LOGIN=... gather-breaker-facts.sh <owner/repo> <spec-mode> <merge-mode> <deploy-mode>
# The three arguments are the effective modes (effective-mode.sh). All `human` reads nothing (AC9.3).
# A fact that cannot be read is null and named in `unreadable`; the decision then fails (AC9.4).
# Exit status is 0 whenever JSON was printed. NOW_EPOCH overrides "now" for tests.
set -uo pipefail

repo="${1:-}"
login="${GATEKEEPER_LOGIN:-}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=limits.sh disable=SC1091
source "${here}/limits.sh"
required="${REQUIRED_CHECKS:-${DEFAULT_REQUIRED_CHECKS}}"
max_walk=50

if [[ "${2:-}" == human && "${3:-}" == human && "${4:-}" == human ]]; then
  echo '{"skipped": true, "unreadable": []}'
  exit 0
fi

now="${NOW_EPOCH:-$(date -u +%s)}"
now_iso=$(date -u -d "@${now}" +%Y-%m-%dT%H:%M:%SZ)
day_ago=$(date -u -d "@$((now - 86400))" +%Y-%m-%dT%H:%M:%SZ)
week_ago=$(date -u -d "@$((now - 604800))" +%Y-%m-%dT%H:%M:%SZ)

unreadable=()
bad() { unreadable+=("$1"); }
[[ -n "${repo}" ]] || bad "repo is empty"
[[ -n "${login}" ]] || bad "gatekeeper login is empty"

open_paused=null
last_closed_at=null
head_red=null
oldest=null
reverts=null

# Reads every page; an empty or non-array answer is an error, never "nothing found".
list() { # <path>: prints one JSON array
  local out
  out=$(gh api "$1" --paginate 2>/dev/null) || return 1
  jq -cs 'if length > 0 and all(.[]; type == "array") then add else error("not arrays") end' <<<"${out}" 2>/dev/null
}
# red: a required check failed. green: every required check completed with success. Anything else
# (running, missing, or cancelled because a newer commit replaced the run) is neither.
classify() { # <checks json>: prints red|green|other
  jq -er --arg req "${required}" '
    ($req | split("|")) as $r | . as $c
    | [$r[] as $n | ([$c[] | select(.name == $n)] | .[0])] as $e
    | if any($e[]; . != null and .status == "completed" and .conclusion != "success" and .conclusion != "cancelled") then "red"
      elif all($e[]; . != null and .status == "completed" and .conclusion == "success") then "green"
      else "other" end' <<<"$1" 2>/dev/null
}

if ((${#unreadable[@]} == 0)); then
  if out=$(list "repos/${repo}/issues?labels=autonomy-paused&state=open&per_page=100"); then
    # The issues endpoint also lists pull requests.
    open_paused=$(jq '[.[] | select(has("pull_request") | not)] | length' <<<"${out}")
  else
    bad "open autonomy-paused issues unreadable"
  fi

  if out=$(list "repos/${repo}/issues?labels=autonomy-paused&state=closed&per_page=100"); then
    last_closed_at=$(jq -c '[.[] | select(has("pull_request") | not) | .closed_at]
      | if any(.[]; type != "string") then error("no closed_at") else max end' <<<"${out}" 2>/dev/null) \
      || { last_closed_at=null; bad "closed autonomy-paused issues unreadable"; }
  else
    bad "closed autonomy-paused issues unreadable"
  fi

  # AC8: commits of the last 7 days whose subject is a revert.
  if out=$(list "repos/${repo}/commits?sha=main&since=${week_ago}&per_page=100"); then
    reverts=$(jq -c '[.[] | {sha, subject: (.commit.message | split("\n")[0]), committed_at: .commit.committer.date}
      | select(.subject | test("\\ARevert \"|\\Arevert:|\\Arevert\\([^)]*\\):"))]' <<<"${out}" 2>/dev/null) \
      || { reverts=null; bad "commit list unreadable"; }
  else
    bad "commit list unreadable"
  fi

  # AC7: walk back from the head of main to the first commit whose required checks are all green.
  if commits=$(gh api "repos/${repo}/commits?sha=main&per_page=${max_walk}" 2>/dev/null) \
    && jq -e 'type == "array" and length > 0 and all(.[]; (.sha | type) == "string" and (.commit.committer.date | type) == "string")' \
      <<<"${commits}" >/dev/null 2>&1; then
    walked=0
    stopped=0
    prev=null
    head_red=false
    while IFS=$'\t' read -r sha date; do
      if ! checks=$(bash "${here}/check-runs.sh" "${repo}" "${sha}" </dev/null) || ! cls=$(classify "${checks}"); then
        bad "check runs of ${sha} unreadable"
        head_red=null
        break
      fi
      walked=$((walked + 1))
      if ((walked == 1)); then
        [[ "${cls}" == red ]] || { stopped=1; break; }
        head_red=true
      fi
      [[ "${cls}" == green ]] && { stopped=1; break; }
      prev=$(jq -cn --arg s "${sha}" --arg d "${date}" '{sha: $s, committed_at: $d}')
      # Older than a day: the run began even earlier, so the exact start does not matter.
      if [[ "${date}" < "${day_ago}" ]]; then stopped=1; break; fi
    done < <(jq -r '.[] | [.sha, .commit.committer.date] | @tsv' <<<"${commits}")

    if [[ "${head_red}" == true ]]; then
      if ((stopped == 0)); then
        head_red=null
        bad "red run is longer than ${max_walk} commits"
      else
        oldest="${prev}"
        osha=$(jq -r .sha <<<"${oldest}")
        odate=$(jq -r .committed_at <<<"${oldest}")
        gk=false
        if [[ ! "${odate}" < "${day_ago}" ]]; then
          # Same test as count-autonomous-merges.sh: merged_by, or the gate:auto label.
          if prs=$(gh api "repos/${repo}/commits/${osha}/pulls" 2>/dev/null) \
            && [[ -n "${prs}" ]] && pr=$(jq -c --arg s "${osha}" '[.[] | select(.merge_commit_sha == $s and .merged_at != null)] | .[0] // null' <<<"${prs}" 2>/dev/null); then
            if [[ "${pr}" == null ]]; then
              gk=false
            elif jq -e '[.labels[]?.name] | index("gate:auto") != null' <<<"${pr}" >/dev/null; then
              gk=true
            elif by=$(gh api "repos/${repo}/pulls/$(jq -r .number <<<"${pr}")" 2>/dev/null | jq -er '.merged_by.login // ""'); then
              [[ "${by}" == "${login}" ]] && gk=true
            else
              gk=null
              bad "merger of ${osha} unreadable"
            fi
          else
            gk=null
            bad "pull request of ${osha} unreadable"
          fi
        fi
        oldest=$(jq -c --argjson g "${gk}" '. + {gatekeeper: $g}' <<<"${oldest}")
      fi
    fi
  else
    bad "commits of main unreadable"
  fi
fi

jq -n --arg now "${now_iso}" --argjson paused "${open_paused}" --argjson closed "${last_closed_at}" \
  --argjson red "${head_red}" --argjson oldest "${oldest}" --argjson reverts "${reverts}" \
  --args '{
    now: $now,
    open_paused: $paused,
    last_closed_at: $closed,
    head_red: $red,
    red_run_oldest: $oldest,
    reverts: $reverts,
    unreadable: $ARGS.positional
  }' "${unreadable[@]}"
