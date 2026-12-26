#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check() evals single-quoted conditions on purpose
# Tests decide-deploy.sh (spec 024 AC1 to AC4) and the shared definitions. Run from the repo root.
set -uo pipefail

script="$PWD/tools/gates/decide-deploy.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

# shellcheck source=limits.sh disable=SC1091
source "$PWD/tools/gates/limits.sh"

good=$(jq -n --arg req "${DEFAULT_REQUIRED_CHECKS}" '{
  version: "v1.2.4", latest_release: "v1.2.4", production_version: "v1.2.2", ancestor: true,
  staging_success: true, version_deployed: false,
  required_checks: ($req | split("|")),
  checks: [($req | split("|"))[] | {name: ., status: "completed", conclusion: "success"}],
  open_incidents: 0, migrations: ["CREATE TABLE a (id int);"], gatekeeper_deploys_24h: 1, unreadable: []}')
echo "${good}" >"${tmp}/good.json"

# decide <mode> <jq filter applied to the good facts>
decide() { jq -c "$2" <<<"${good}" >"${tmp}/f.json"; bash "${script}" "$1" "${tmp}/f.json"; }
action() { jq -r .action <<<"$1"; }
reasons() { jq -r '.reasons | join(" | ")' <<<"$1"; }

out=$(decide agent .); code=$?
check "agent with every condition true dispatches (AC1)" '[[ "$(action "${out}")" == dispatch && ${code} == 0 ]]'
out=$(decide shadow .)
check "shadow with every condition true only records (AC2)" '[[ "$(action "${out}")" == record ]]'
out=$(bash "${script}" human "${tmp}/missing.json"); code=$?
check "human mode is none and reads nothing (AC2)" '[[ "$(action "${out}")" == none && ${code} == 0 ]]'

# One fixture per failing condition (AC3): name, filter, text the reason must contain.
fail_case() {
  local want="$3" # check() has its own $1 to $3
  out=$(decide agent "$2"); code=$?
  check "$1 gives human naming it (AC3)" '[[ "$(action "${out}")" == human && "$(reasons "${out}")" == *"${want}"* && ${code} == 0 ]]'
}
fail_case "not the latest release" '.latest_release = "v1.2.5"' "latest release"
fail_case "version equal to production" '.production_version = "v1.2.4"' "newer than production"
fail_case "version older than production" '.production_version = "v1.10.0"' "newer than production"
fail_case "production not an ancestor" '.ancestor = false' "newer than production"
fail_case "staging without success" '.staging_success = false' "staging"
fail_case "a required check failed" '.checks[0].conclusion = "failure"' "required checks"
fail_case "a required check still running" '.checks[1].status = "in_progress" | .checks[1].conclusion = null' "required checks"
fail_case "a required check missing" '.checks = .checks[1:]' "required checks"
fail_case "open incident" '.open_incidents = 1' "incident"
for sql in "DROP TABLE a;" "alter table a rename to b;" "TRUNCATE a;" "delete from a;" "ALTER TABLE a ALTER COLUMN c TYPE bigint;"; do
  fail_case "destructive migration (${sql})" ".migrations = [\"${sql}\"]" "destructive migration"
done
fail_case "two gatekeeper deploys in 24 hours" '.gatekeeper_deploys_24h = 2' "gatekeeper production deploys"
fail_case "version already deployed (rolled back)" '.version_deployed = true' "already exists"

out=$(decide agent '.gatekeeper_deploys_24h = 1')
check "one gatekeeper deploy is still under the cap (AC3.6)" '[[ "$(action "${out}")" == dispatch ]]'
out=$(decide agent '.production_version = "v1.2.3"')
check "newer than a rolled-back production version dispatches (AC3.1)" '[[ "$(action "${out}")" == dispatch ]]'
out=$(decide agent '.migrations = []')
check "no migrations is fine (AC3.5)" '[[ "$(action "${out}")" == dispatch ]]'
out=$(decide shadow '.open_incidents = 1')
check "shadow with a false condition is human, not record (AC2)" '[[ "$(action "${out}")" == human ]]'

# Facts that cannot be read (AC4): never dispatch, exit 0.
unread_case() {
  out=$(decide agent "$2"); code=$?
  check "$1 gives human (AC4)" '[[ "$(action "${out}")" == human && ${code} == 0 && -n "$(reasons "${out}")" ]]'
}
for k in version latest_release production_version ancestor staging_success version_deployed checks required_checks \
  open_incidents migrations gatekeeper_deploys_24h unreadable; do
  unread_case "missing ${k}" "del(.${k})"
  unread_case "null ${k}" ".${k} = null"
done
unread_case "gatekeeper login unreadable" '.unreadable = ["gatekeeper login is empty"]'
unread_case "version not semver" '.version = "main" | .latest_release = "main"'
unread_case "production version with newline" '.production_version = "v1.0.0\n"'
unread_case "wrong type for incidents" '.open_incidents = "0"'
unread_case "migration that is not a string" '.migrations = [1]'
unread_case "empty required checks" '.required_checks = []'

echo '{"version": ' >"${tmp}/bad.json"
out=$(bash "${script}" agent "${tmp}/bad.json"); code=$?
check "truncated JSON gives human, exit 0 (AC4)" '[[ "$(action "${out}")" == human && ${code} == 0 ]]'
echo '[1]' >"${tmp}/arr.json"
out=$(bash "${script}" agent "${tmp}/arr.json"); code=$?
check "JSON that is not an object gives human (AC4)" '[[ "$(action "${out}")" == human && ${code} == 0 ]]'
out=$(bash "${script}" agent "${tmp}/missing.json"); code=$?
check "missing facts file gives human (AC4)" '[[ "$(action "${out}")" == human && ${code} == 0 ]]'
out=$(bash "${script}" bogus "${tmp}/good.json")
check "unknown mode gives human (AC4)" '[[ "$(action "${out}")" == human ]]'

# Parity (AC3.3, AC3.5): the shared definitions must match the merge-policy scripts.
escaped=${DESTRUCTIVE_SQL_REGEX//\\/\\\\}
check "destructive-SQL pattern matches check-merge-policy.sh" 'grep -qF -- "${escaped}" tools/gates/check-merge-policy.sh'
check "required checks match gather-facts.sh" 'grep -qF -- "${DEFAULT_REQUIRED_CHECKS}" tools/gates/gather-facts.sh'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all decide-deploy cases passed"
