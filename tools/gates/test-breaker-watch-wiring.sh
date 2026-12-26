#!/usr/bin/env bash
# Runs the real script of breaker-watch.yml with a fake `gh`, and checks its wiring (spec 024 AC7 to
# AC9). Run from the repo root.
# shellcheck disable=SC2016  # literal ${{ }} text matched in files, not expansions
set -euo pipefail
wf=.github/workflows/breaker-watch.yml
fail() {
  echo "FAIL: $*"
  exit 1
}
for gate in SPEC MERGE DEPLOY; do
  grep -qF "override: \${{ vars.GATE_MODE_${gate} }}" "${wf}" || fail "the ${gate} gate's own mode is not read"
  grep -qF "${gate}: \${{ steps.${gate,,}.outputs.mode }}" "${wf}" || fail "the ${gate} mode is not passed on"
done
grep -qF 'GATEKEEPER_LOGIN: ${{ vars.GATEKEEPER_LOGIN }}' "${wf}" || fail "the gatekeeper's login is not passed on"
[[ $(grep -cE '^      [a-z-]+: write' "${wf}") == 1 ]] || fail "issues is the only write permission"
for p in "contents: read" "checks: read" "pull-requests: read" "issues: write"; do
  grep -qE "^      ${p}" "${wf}" || fail "missing permission ${p}"
done
grep -qF 'group: breaker-watch' <<<"$(grep -A1 '^concurrency:' "${wf}")" || fail "runs must not overlap"

tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
mkdir "${tmp}/bin"
sed -n '/^        run: |$/,$p' "${wf}" | sed '1d; s/^          //' >"${tmp}/script.sh"
sed -i "s#> facts.json#> ${tmp}/facts.json#; s# facts.json# ${tmp}/facts.json#; s#decision.json#${tmp}/decision.json#g" "${tmp}/script.sh"
cat >"${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"${CALLS}"
[[ -n "${GH_FAIL:-}" ]] && exit 1
done_check() { echo "{\"check_runs\":[{\"id\":1,\"name\":\"CI\",\"status\":\"completed\",\"conclusion\":\"$1\"}]}"; }
now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
case "$2" in
  *"/issues?"*) echo '[]' ;;
  *"/commits?sha=main"*) echo "[{\"sha\":\"bad\",\"commit\":{\"message\":\"x\",\"committer\":{\"date\":\"${now}\"}}},{\"sha\":\"good\",\"commit\":{\"message\":\"y\",\"committer\":{\"date\":\"${now}\"}}}]" ;;
  */commits/bad/check-runs*) done_check "${HEAD}" ;;
  */commits/good/check-runs*) done_check success ;;
  */commits/bad/pulls) echo '[{"number":5,"merge_commit_sha":"bad","merged_at":"x","labels":[]}]' ;;
  */pulls/5) echo '{"merged_by":{"login":"bot[bot]"}}' ;;
  create) ;;
  *) echo "unexpected: $*" >&2; exit 98 ;;
esac
STUB
chmod +x "${tmp}/bin/gh"
# run <mode> <head conclusion>: runs the workflow's script; sets code and opened
run() {
  code=0
  : >"${tmp}/calls"
  env PATH="${tmp}/bin:${PATH}" CALLS="${tmp}/calls" HEAD="$2" REQUIRED_CHECKS=CI GATEKEEPER_LOGIN='bot[bot]' SPEC=human MERGE="$1" DEPLOY=human \
    GITHUB_REPOSITORY=o/r GITHUB_STEP_SUMMARY=/dev/null bash -eo pipefail "${tmp}/script.sh" >"${tmp}/log" 2>&1 || code=$?
  opened=$(grep -c '^issue create' "${tmp}/calls" || true)
}
run agent failure
[[ ${code} == 0 && ${opened} == 1 ]] || { cat "${tmp}/log"; fail "a red main after the gatekeeper's merge must open the breaker"; }
run agent success
[[ ${code} == 0 && ${opened} == 0 ]] || { cat "${tmp}/log"; fail "a green main must pass quietly"; }
run human failure
[[ ${code} == 0 && ! -s "${tmp}/calls" ]] || { cat "${tmp}/log"; fail "with every gate human nothing is read"; }
GH_FAIL=1 run agent failure
grep -q "::error::" "${tmp}/log" || fail "the failed job must say why"
[[ ${code} != 0 && ${opened} == 0 ]] || { cat "${tmp}/log"; fail "unreadable facts must fail the job"; }
echo "the breaker watch is wired correctly"
