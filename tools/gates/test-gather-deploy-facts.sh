#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check() evals single-quoted conditions on purpose
# Tests gather-deploy-facts.sh against a stubbed `gh` (spec 024 AC3 to AC5). Run from the repo root.
set -uo pipefail

script="$PWD/tools/gates/gather-deploy-facts.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

check "only read-only gh api calls" \
  '! grep -Eq "(-X|--method)[ =]*(POST|PUT|PATCH|DELETE)|(^|[^a-z])gh (pr|issue|workflow|label) |gh api[^|]* (-f|-F|--field|--raw-field|--input)" "${script}"'

# Stub: `gh api <path> [--jq .content]` serves ${FX}/<name>.json; a missing file is an API error.
mkdir "${tmp}/bin" "${tmp}/fx"
cat >"${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
[[ "$1" == api ]] || { echo "unexpected gh call: $*" >&2; exit 98; }
p="$2"
case "${p}" in
  repos/o/r/releases/latest) f=latest ;;
  "repos/o/r/deployments?environment=production&per_page=100") f=prod ;;
  "repos/o/r/deployments?environment=staging&per_page=100") f=stg ;;
  repos/o/r/deployments/*/statuses?per_page=100) id="${p#repos/o/r/deployments/}"; f="status-${id%%/*}" ;;
  "repos/o/r/commits/main/check-runs?per_page=100&page=1") f=checks ;;
  "repos/o/r/commits/main/check-runs?per_page=100&page=2") f=checks2 ;;
  "repos/o/r/issues?labels=incident&state=open&per_page=100") f=issues ;;
  repos/o/r/compare/*) f=compare ;;
  repos/o/r/contents/*) f="content-$(basename "${p%%\?*}")" ;;
  *) echo "unexpected gh path: ${p}" >&2; exit 98 ;;
esac
cat "${FX}/${f}.json" 2>/dev/null || exit 1
STUB
chmod +x "${tmp}/bin/gh"
export FX="${tmp}/fx"
put() { echo "$2" >"${FX}/$1.json"; }
since_ok=$(date -u -d '2 hours ago' +%Y-%m-%dT%H:%M:%SZ)
old=$(date -u -d '30 hours ago' +%Y-%m-%dT%H:%M:%SZ)
run() { GATEKEEPER_LOGIN="${GK-bot}" PATH="${tmp}/bin:${PATH}" REQUIRED_CHECKS="CI|Sec" bash "${script}" "${REPO-o/r}" "${VER-v1.2.4}" 2>/dev/null; }

reset() {
  rm -f "${FX}"/*
  put latest '{"tag_name":"v1.2.4"}'
  put prod "[{\"id\":13,\"description\":\"v1.2.3\",\"created_at\":\"${since_ok}\",\"payload\":{\"actor\":\"bot\"}},
    {\"id\":12,\"description\":\"v1.2.3\",\"created_at\":\"${since_ok}\",\"payload\":{\"actor\":\"alice\"}},
    {\"id\":11,\"description\":\"v1.2.2\",\"created_at\":\"${old}\",\"payload\":{\"actor\":\"bot\"}},
    {\"id\":10,\"description\":\"production\",\"created_at\":\"${since_ok}\",\"payload\":{\"actor\":\"bot\"}},
    {\"id\":9,\"description\":\"v1.2.1\",\"created_at\":\"${since_ok}\",\"payload\":{}}]"
  put status-13 '[{"state":"failure"}]'
  put status-12 '[{"state":"failure"}]'
  put status-11 '[{"state":"inactive"},{"state":"success"}]'
  put stg '[{"id":20,"description":"v1.2.4"},{"id":19,"description":"v1.2.3"}]'
  put status-20 '[{"state":"success"}]'
  put checks '{"total_count":3,"check_runs":[{"id":1,"name":"CI","status":"completed","conclusion":"failure"},{"id":2,"name":"CI","status":"completed","conclusion":"success"},{"id":3,"name":"Sec","status":"completed","conclusion":"success"}]}'
  put issues '[{"number":5,"pull_request":{}}]'
  put compare '{"status":"ahead","files":[{"filename":"app/src/main/resources/db/migration/V9__a.sql","status":"added"},{"filename":"app/src/main/resources/db/migration/V1__old.sql","status":"removed"},{"filename":"README.md","status":"modified"}]}'
  printf 'CREATE TABLE a (id int);\n' | base64 >"${FX}/content-V9__a.sql.json"
}

reset
out=$(run); code=$?
check "output is valid JSON and exit 0" '[[ ${code} == 0 ]] && jq -e . <<<"${out}" >/dev/null'
check "latest release read" '[[ "$(jq -r .latest_release <<<"${out}")" == v1.2.4 ]]'
check "production version is the newest with success, skipping failed rollbacks (AC3.1)" '[[ "$(jq -r .production_version <<<"${out}")" == v1.2.2 ]]'
check "version is not deployed yet (AC3.7)" '[[ "$(jq -r .version_deployed <<<"${out}")" == false ]]'
check "only exact-version descriptions with the gatekeeper actor in 24h count (AC5)" '[[ "$(jq -r .gatekeeper_deploys_24h <<<"${out}")" == 1 ]]'
check "staging success read (AC3.2)" '[[ "$(jq -r .staging_success <<<"${out}")" == true ]]'
check "newest run per check name wins (AC3.3)" '[[ "$(jq -c "[.checks[] | .conclusion]" <<<"${out}")" == "[\"success\",\"success\"]" ]]'
check "pull requests are not incidents (AC3.4)" '[[ "$(jq -r .open_incidents <<<"${out}")" == 0 ]]'
check "only non-removed migrations under the folder are read (AC3.5)" '[[ "$(jq -c .migrations <<<"${out}")" == "[\"CREATE TABLE a (id int);\"]" ]]'
check "ancestor true and nothing unreadable" '[[ "$(jq -r .ancestor <<<"${out}")" == true && "$(jq -c .unreadable <<<"${out}")" == "[]" ]]'

put prod "[{\"id\":13,\"description\":\"v1.2.4\",\"created_at\":\"${since_ok}\",\"payload\":\"bot\"},{\"id\":11,\"description\":\"v1.2.2\",\"created_at\":\"${old}\"}]"
out=$(run)
check "a deployment of this version in any state is seen; a string payload is not an actor (AC3.7, AC5)" \
  '[[ "$(jq -r .version_deployed <<<"${out}")" == true && "$(jq -r .gatekeeper_deploys_24h <<<"${out}")" == 0 ]]'

# Unreadable facts are null and named; exit stays 0 (AC4).
unreadable_case() {
  local field="$2" # check() has its own $2
  out=$(run); code=$?
  check "$1 is unreadable, exit 0 (AC4)" '[[ ${code} == 0 && "$(jq -r ".unreadable | length" <<<"${out}")" -ge 1 && "$(jq -r "${field}" <<<"${out}")" == null ]]'
}
reset; rm "${FX}/latest.json"; unreadable_case "missing latest release" .latest_release
reset; rm "${FX}/prod.json"; unreadable_case "production deployments error" .production_version
reset; put prod 'not json'; unreadable_case "malformed production JSON" .production_version
reset; put status-11 ''; unreadable_case "empty statuses response" .production_version
reset; rm "${FX}/status-11.json"; unreadable_case "production statuses error" .production_version
reset
{ jq -nc '[range(1000; 1100) | {id: ., description: "production"}]'; jq -c . "${FX}/prod.json"; } >"${tmp}/pages" && mv "${tmp}/pages" "${FX}/prod.json"
out=$(run)
check "the version is found on the second page of deployments" \
  '[[ "$(jq -r .production_version <<<"${out}")" == v1.2.2 && "$(jq -c .unreadable <<<"${out}")" == "[]" ]]'
check "every list is read to the last page" '[[ "$(grep -c "gh api .*--paginate" "${script}")" == 1 ]] && ! grep -Eq "gh api [^|]*(deployments|statuses|issues)" "${script}"'
reset; put prod '[]'; out=$(run)
check "no production version yet is null (AC4)" '[[ "$(jq -r .production_version <<<"${out}")" == null ]]'
reset; rm "${FX}/stg.json"; unreadable_case "staging error" .staging_success
reset; put checks "$(jq -nc '{check_runs: [range(100) | {id: ., name: "act"}]}')"; unreadable_case "a missing second page of check runs" .checks
reset; mv "${FX}/checks.json" "${FX}/checks2.json"
put checks "$(jq -nc '{check_runs: [range(1000; 1100) | {id: ., name: "act", status: "completed", conclusion: "skipped",
  output: {summary: ("x" * 3000)}}]}')" # as large as a real page
out=$(run)
check "the checks are found behind 100 skipped jobs on main (AC3.3)" \
  '[[ "$(jq -r "[.checks[] | select(.name != \"act\") | .conclusion] | join(\",\")" <<<"${out}")" == "success,success" ]]'
reset; put checks 'oops'; unreadable_case "malformed check runs" .checks
reset; rm "${FX}/issues.json"; unreadable_case "issues error" .open_incidents
reset; rm "${FX}/compare.json"; unreadable_case "missing tag (compare fails)" .ancestor
reset; put compare "$(jq -nc '{status:"ahead",files:[range(300)|{filename:"x",status:"added"}]}')"; unreadable_case "300 files in compare" .ancestor
reset; rm "${FX}/content-V9__a.sql.json"; unreadable_case "migration content error" .migrations
reset; : >"${FX}/content-V9__a.sql.json"; unreadable_case "migration over 1 MB (empty content)" .migrations
reset; GK="" unreadable_case "empty gatekeeper login" .latest_release
reset; VER="main" unreadable_case "version not vX.Y.Z" .latest_release
reset; REPO="" unreadable_case "empty repo" .latest_release

reset; put compare '{"status":"diverged","files":[]}'; out=$(run)
check "production tag not an ancestor gives ancestor false (AC4)" '[[ "$(jq -r .ancestor <<<"${out}")" == false ]]'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all gather-deploy-facts cases passed"
