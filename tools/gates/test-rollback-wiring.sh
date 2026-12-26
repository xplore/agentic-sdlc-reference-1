#!/usr/bin/env bash
# Text checks on the automatic rollback (spec 023): each one, if broken, would only show up during
# a failed production deploy. Run from the repo root.
# shellcheck disable=SC2016  # literal ${{ }} and ${VAR} text matched in files, not expansions
set -euo pipefail

deploy=.github/workflows/deploy.yml
rollback=.github/workflows/rollback.yml
fail() {
  echo "FAIL: $*"
  exit 1
}
# job <name> <file>: the text of one job
job() { sed -n "/^  $1:\$/,/^  [a-z][a-z-]*:\$/p" "$2"; }

grep -qF 'smoke: ${{ steps.smoke.outcome }}' <<<"$(job deploy "${deploy}")" || fail "the deploy job must expose the smoke outcome"
grep -qF 'id: smoke' <<<"$(job deploy "${deploy}" | grep -A1 -F -- '- name: Smoke test')" || fail "the smoke step needs id: smoke"
grep -qF "if: always() && inputs.environment == 'production' && needs.deploy.outputs.smoke == 'failure'" <<<"$(job rollback "${deploy}")" \
  || fail "the rollback must run only for a failed production smoke test, and despite the failed job"
[[ $(grep -cF 'bash tools/gates/check-deploy-actor.sh' "${deploy}") == 1 ]] || fail "the deploy job must check who started it"
grep -qF 'uses: ./.github/workflows/deploy.yml' "${rollback}" && fail "a rollback must never call deploy.yml"

grep -qE '^    needs: deploy$' <<<"$(job rollback "${deploy}")" || fail "the rollback job must need the deploy job"
grep -qF 'if: always()' <<<"$(grep -A1 -F -- '- name: Open the incident issue' "${rollback}")" || fail "the incident must open even when the rollback fails"
grep -qF 'bash tools/gates/render-incident.sh labels' "${rollback}" || fail "the incident labels, and so the breaker, come from render-incident.sh"

# GitHub refuses to start a workflow whose caller grants less than a called job asks for.
for caller in "rollback ${deploy}" "deploy-staging .github/workflows/release.yml"; do
  read -r name file <<<"${caller}"
  for p in "contents: read" "packages: read" "issues: write" "deployments: write"; do
    grep -qE "^      ${p}\$" <<<"$(job "${name}" "${file}")" || fail "${file} (${name}) must grant ${p}"
  done
done

# Started by hand there is no environment input, so it must fall back to staging everywhere.
grep -qF "TARGET_ENV: \${{ inputs.environment || 'staging' }}" "${rollback}" || fail "a drill must target staging"
[[ $(grep -F 'vars.RENDER_PRODUCTION_SERVICE_ID' "${rollback}") == *"inputs.environment == 'production' && vars.RENDER_PRODUCTION_SERVICE_ID || vars.RENDER_STAGING_SERVICE_ID"* ]] \
  || fail "only a caller that names production may reach the production service"
grep -q 'environment:' <<<"$(sed -n '/^  workflow_dispatch:/,/^permissions:/p' "${rollback}")" && fail "a person must not choose the environment of a drill"
grep -qF -- '--arg desc "${TARGET}"' "${rollback}" || fail "the deployment description must be the version, or the next rollback skips it"
echo "the automatic rollback is wired correctly"
