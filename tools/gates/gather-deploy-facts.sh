#!/usr/bin/env bash
# Builds the facts JSON for decide-deploy.sh (spec 024 AC3 to AC5). Read-only: only `gh api` GETs.
# Usage: GH_TOKEN=... GATEKEEPER_LOGIN=... gather-deploy-facts.sh <owner/repo> <version>
# A fact that cannot be read is null and named in `unreadable`; the decision then says `human`.
# Exit status is 0 whenever JSON was printed.
set -uo pipefail

repo="${1:-}"
version="${2:-}"
login="${GATEKEEPER_LOGIN:-}"
migrations_dir="app/src/main/resources/db/migration/"
version_re='^v[0-9]+\.[0-9]+\.[0-9]+$'
# shellcheck source=limits.sh disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/limits.sh"
required="${REQUIRED_CHECKS:-${DEFAULT_REQUIRED_CHECKS}}"

unreadable=()
bad() { unreadable+=("$1"); }
[[ -n "${repo}" ]] || bad "repo is empty"
[[ "${version}" =~ ${version_re} ]] || bad "version is not vX.Y.Z"
[[ -n "${login}" ]] || bad "gatekeeper login is empty"

latest_release=null
production_version=null
staging_success=null
version_deployed=null
gatekeeper_deploys=null
checks=null
open_incidents=null
ancestor=null
migrations=null

# Reads every page: each deploy leaves two records, so a limit of one page would be reached for good.
list() { # <path>: prints one JSON array
  local out
  out=$(gh api "$1" --paginate 2>/dev/null) || return 1
  jq -cs 'if length > 0 and all(.[]; type == "array") then add else error("not arrays") end' <<<"${out}" 2>/dev/null
}
has_success() { # <deployment id>: prints true|false
  local out
  out=$(list "repos/${repo}/deployments/$1/statuses?per_page=100") || return 1
  jq 'any(.[]; .state == "success")' <<<"${out}"
}

if ((${#unreadable[@]} == 0)); then
  if out=$(gh api "repos/${repo}/releases/latest" 2>/dev/null) && latest_release=$(jq -c '.tag_name | if type == "string" then . else error("x") end' <<<"${out}" 2>/dev/null); then :; else
    latest_release=null
    bad "latest release unreadable"
  fi

  # Production history, newest first. Only exact vX.Y.Z descriptions are versions.
  if prod=$(list "repos/${repo}/deployments?environment=production&per_page=100"); then
    version_deployed=$(jq --arg v "${version}" 'any(.[]; .description == $v)' <<<"${prod}")
    since=$(date -u -d '24 hours ago' +%Y-%m-%dT%H:%M:%SZ)
    gatekeeper_deploys=$(jq --arg l "${login}" --arg since "${since}" '
      [.[] | select((.description // "") | test("\\Av[0-9]+\\.[0-9]+\\.[0-9]+\\z"))
           | select((.created_at // "") >= $since)
           | select((.payload | type) == "object" and .payload.actor == $l)] | length' <<<"${prod}")
    production_version=null
    ok=1
    while read -r id desc; do
      [[ -n "${id}" ]] || continue
      if s=$(has_success "${id}"); then
        if [[ "${s}" == true ]]; then
          production_version=$(jq -n --arg v "${desc}" '$v')
          break
        fi
      else
        ok=0
        break
      fi
    done < <(jq -r '.[] | select((.description // "") | test("\\Av[0-9]+\\.[0-9]+\\.[0-9]+\\z")) | "\(.id) \(.description)"' <<<"${prod}")
    ((ok == 1)) || { production_version=null; bad "production statuses unreadable"; }
  else
    bad "production deployments unreadable"
  fi

  if stg=$(list "repos/${repo}/deployments?environment=staging&per_page=100"); then
    staging_success=false
    ok=1
    while read -r id; do
      [[ -n "${id}" ]] || continue
      if s=$(has_success "${id}"); then
        if [[ "${s}" == true ]]; then
          staging_success=true
          break
        fi
      else
        ok=0
        break
      fi
    done < <(jq -r --arg v "${version}" '.[] | select(.description == $v) | .id' <<<"${stg}")
    ((ok == 1)) || { staging_success=null; bad "staging statuses unreadable"; }
  else
    bad "staging deployments unreadable"
  fi

  # Newest run of each name wins (highest id).
  if out=$(gh api "repos/${repo}/commits/main/check-runs?per_page=100" 2>/dev/null) \
    && checks=$(jq -c 'if (.check_runs | type) == "array" and (.total_count == (.check_runs | length)) and (.check_runs | length) < 100 then
        [.check_runs | group_by(.name)[] | sort_by(.id) | last | {name, status, conclusion}] else error("x") end' <<<"${out}" 2>/dev/null); then :; else
    checks=null
    bad "check runs unreadable"
  fi

  if out=$(list "repos/${repo}/issues?labels=incident&state=open&per_page=100"); then
    # The issues endpoint also lists pull requests.
    open_incidents=$(jq '[.[] | select(has("pull_request") | not)] | length' <<<"${out}")
  else
    bad "incident issues unreadable"
  fi

  if [[ "${production_version}" != null ]]; then
    prod_tag=$(jq -r . <<<"${production_version}")
    if cmp=$(gh api "repos/${repo}/compare/${prod_tag}...${version}" 2>/dev/null) \
      && jq -e '(.status | type) == "string" and (.files | type) == "array" and (.files | length) < 300' <<<"${cmp}" >/dev/null 2>&1; then
      ancestor=$(jq '.status == "ahead" or .status == "identical"' <<<"${cmp}")
      migrations='[]'
      while read -r f; do
        [[ -n "${f}" ]] || continue
        # GitHub returns an empty `content` for files over 1 MB, so empty counts as unreadable.
        if body=$(gh api "repos/${repo}/contents/${f}?ref=${version}" --jq .content 2>/dev/null) \
          && [[ -n "${body}" ]] && text=$(base64 -d <<<"${body}" 2>/dev/null); then
          migrations=$(jq -c --arg b "${text}" '. + [$b]' <<<"${migrations}")
        else
          migrations=null
          bad "migration ${f} unreadable"
          break
        fi
      done < <(jq -r --arg d "${migrations_dir}" '.files[] | select(.status != "removed")
        | select(.filename | startswith($d) and endswith(".sql")) | .filename' <<<"${cmp}")
    else
      bad "comparison of production and version unreadable"
    fi
  fi
fi

jq -n --arg version "${version}" --arg required "${required}" \
  --argjson latest "${latest_release}" --argjson prod "${production_version}" \
  --argjson staging "${staging_success}" --argjson deployed "${version_deployed}" \
  --argjson gk "${gatekeeper_deploys}" --argjson checks "${checks}" --argjson inc "${open_incidents}" \
  --argjson ancestor "${ancestor}" --argjson migrations "${migrations}" \
  --args '{
    version: $version,
    latest_release: $latest,
    production_version: $prod,
    ancestor: $ancestor,
    staging_success: $staging,
    version_deployed: $deployed,
    required_checks: ($required | split("|")),
    checks: $checks,
    open_incidents: $inc,
    migrations: $migrations,
    gatekeeper_deploys_24h: $gk,
    unreadable: $ARGS.positional
  }' "${unreadable[@]}"
