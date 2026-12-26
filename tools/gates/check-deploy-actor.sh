#!/usr/bin/env bash
# Production actor check (spec 023 AC1). Exit 0 if ACTOR may start a production deploy, else 1.
# Env: ACTOR, PROD_APPROVERS (comma or space separated logins), GATEKEEPER_LOGIN, GATE_MODE*, and
# GITHUB_REPOSITORY and GH_TOKEN (issues: read) for the breaker.
# A PROD_APPROVERS member passes in every mode. The gatekeeper passes only when the effective
# deploy mode is exactly `agent`, so an open or unreadable circuit breaker stops it. An empty actor or empty gatekeeper login never matches.
set -uo pipefail

actor="${ACTOR:-}"
gatekeeper="${GATEKEEPER_LOGIN:-}"
here="$(dirname "${BASH_SOURCE[0]}")"

[[ -n "${actor}" ]] || { echo "check-deploy-actor: empty actor" >&2; exit 1; }

approvers="${PROD_APPROVERS:-}"
read -ra approvers <<<"${approvers//[,$'\n']/ }"
for approver in "${approvers[@]}"; do
  [[ "${approver}" == "${actor}" ]] && exit 0
done

if [[ -n "${gatekeeper}" && "${actor}" == "${gatekeeper}" ]]; then
  mode=$(bash "${here}/effective-mode.sh" deploy) || mode=""
  if [[ "${mode}" == agent ]]; then
    exit 0
  fi
  echo "check-deploy-actor: gatekeeper not allowed, effective deploy mode is not agent" >&2
  exit 1
fi

echo "check-deploy-actor: actor is not an approver" >&2
exit 1
