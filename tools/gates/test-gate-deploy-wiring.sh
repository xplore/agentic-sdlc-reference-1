#!/usr/bin/env bash
# Tests wait-for-main.sh, and text checks on gate-deploy.yml and its caller (spec 024). Run from
# the repo root.
# shellcheck disable=SC2016  # literal ${{ }} text matched in files, not expansions
set -euo pipefail
gate=.github/workflows/gate-deploy.yml
release=.github/workflows/release.yml
deploy=.github/workflows/deploy.yml
fail() {
  echo "FAIL: $*"
  exit 1
}
job() { sed -n "/^  $1:\$/,/^  [a-z][a-z-]*:\$/p" "$2"; }

# The app's key, and any write permission, only in the job that starts the deploy.
[[ $(grep -c 'secrets.GATEKEEPER_PRIVATE_KEY' "${gate}") == 1 ]] || fail "the app's key must be used once"
grep -qF 'secrets.GATEKEEPER_PRIVATE_KEY' <<<"$(job start "${gate}")" || fail "the app's key belongs in the start job"
[[ $(grep -c ': write$' "${gate}") == 1 ]] || fail "the only write permission is the app token's"
grep -qF 'permission-actions: write' <<<"$(job start "${gate}")" || fail "the app token needs actions: write"
grep -qF 'GH_TOKEN: ${{ steps.app.outputs.token }}' <<<"$(job start "${gate}")" || fail "the deploy must be started as the app"
grep -qF "if: needs.mode.outputs.mode == 'agent' && needs.decide.outputs.action == 'dispatch'" <<<"$(job start "${gate}")" \
  || fail "only agent mode and a dispatch decision may start a deploy"
grep -qF "mode: \${{ inputs.dry_run && 'shadow' || steps.gate.outputs.mode }}" "${gate}" || fail "a dry run must become shadow"
grep -qF 'GATEKEEPER_LOGIN: ${{ vars.GATEKEEPER_LOGIN }}' <<<"$(job decide "${gate}")" || fail "the decision needs the gatekeeper's login"
wait_s=$(grep -oE 'wait-for-main.sh "\$\{GITHUB_REPOSITORY\}" [0-9]+' "${gate}" | grep -oE '[0-9]+$')
limit=$(grep -oE 'timeout-minutes: [0-9]+' <<<"$(job decide "${gate}")" | grep -oE '[0-9]+$')
((limit * 60 > wait_s + 300)) || fail "the job must outlast its wait"

# The caller grants what the called jobs ask for, and runs only after staging succeeded.
caller=$(job gate-deploy "${release}")
grep -qF "if: needs.deploy-staging.result == 'success'" <<<"${caller}" || fail "the gate runs only after staging succeeded"
for p in contents checks deployments issues; do
  grep -qE "^      ${p}: read\$" <<<"${caller}" || fail "release.yml must grant ${p}: read"
done
grep -qF 'GATEKEEPER_PRIVATE_KEY: ${{ secrets.GATEKEEPER_PRIVATE_KEY }}' <<<"${caller}" || fail "release.yml must pass the app's key"
grep -qF 'payload: {actor: $actor}' "${deploy}" || fail "a deployment must record who started it, or the daily cap counts 0"
grep -qF 'ACTOR: ${{ github.triggering_actor }}' <<<"$(grep -A6 'name: Record deployment start' "${deploy}")" \
  || fail "the recorded actor must be the triggering actor"

tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
mkdir "${tmp}/bin" "${tmp}/finishes" "${tmp}/stuck"
# Serves the next canned answer on each call, then repeats the last one.
cat >"${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
n=$(($(cat "${T}/n") + 1))
echo "${n}" >"${T}/n"
f="${T}/${n}.json"
[[ -f "${f}" ]] || f="${T}/last.json"
cat "${f}"
STUB
chmod +x "${tmp}/bin/gh"
run() { # <scenario> <max-seconds>
  echo 0 >"${tmp}/$1/n"
  T="${tmp}/$1" PATH="${tmp}/bin:${PATH}" REQUIRED_CHECKS="A|B" POLL_SECONDS=0.1 bash tools/gates/wait-for-main.sh o/r "$2"
}
answer() { echo "{\"check_runs\":[$2]}" >"${tmp}/$1.json"; }
a='{"id":1,"name":"A","status":"completed"}'
b='{"id":2,"name":"B","status":"completed"}'
answer finishes/1 "${a}"
answer finishes/2 "${a},{\"id\":2,\"name\":\"B\",\"status\":\"in_progress\"}"
echo 'oops' >"${tmp}/finishes/3.json"
: >"${tmp}/finishes/4.json"
answer finishes/last "${a},${b}"
out=$(run finishes 30)
[[ "${out}" == "Every required check on main has finished." && $(cat "${tmp}/finishes/n") == 5 ]] \
  || fail "missing, running and unreadable checks must be waited for: ${out}"
answer stuck/last "${a},${b},{\"id\":9,\"name\":\"B\",\"status\":\"queued\"}"
out=$(run stuck 0)
[[ "${out}" == "Stopped waiting after 0 s. Not finished: B" ]] || fail "a newer run of a check counts, and the wait must end: ${out}"
echo "the deploy gate is wired correctly"
