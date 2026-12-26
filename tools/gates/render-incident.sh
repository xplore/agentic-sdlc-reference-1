#!/usr/bin/env bash
# Renders the incident issue for a failed production deploy (spec 023 AC7 to AC9).
# Usage: render-incident.sh body|labels
# Env: RUN_ID, RUN_ATTEMPT, RUN_URL, FAILED_VERSION, TARGET_VERSION (empty = none),
#      ROLLBACK_RESULT, ACTOR, GATEKEEPER_LOGIN, TARGET_ENV (staging changes the first line; unset = production).
# `labels` prints one label per line. `autonomy-paused` is added only when the failed deploy was
# started by the gatekeeper; an empty gatekeeper login never matches.
set -uo pipefail

what="${1:-}"
failed="${FAILED_VERSION:-}"
target="${TARGET_VERSION:-}"
actor="${ACTOR:-}"
gatekeeper="${GATEKEEPER_LOGIN:-}"
migrations_dir="app/src/main/resources/db/migration/"

case "${what}" in
  labels)
    echo incident
    echo needs-human
    if [[ -n "${gatekeeper}" && "${actor}" == "${gatekeeper}" ]]; then
      echo autonomy-paused
    fi
    ;;
  body)
    echo "<!-- rollback-for: ${RUN_ID:-}/${RUN_ATTEMPT:-} -->"
    echo
    if [[ "${TARGET_ENV:-}" == staging ]]; then
      echo "Staging deploy failed its smoke test."
    else
      echo "Production deploy failed its smoke test."
    fi
    echo
    echo "- Failed version: ${failed}"
    echo "- Target version: ${target:-none}"
    echo "- Rollback result: ${ROLLBACK_RESULT:-unknown}"
    echo "- Run: ${RUN_URL:-}"
    if [[ -n "${target}" ]]; then
      # Files only the failed release has: the rollback does not revert the database.
      # Needs both tags in the checkout. --no-renames: a copied file must still count as added.
      if ! added=$(git diff --name-only --no-renames --diff-filter=A "${target}" "${failed}" -- "${migrations_dir}"); then
        echo
        echo "Could not compare the database migrations of the two versions. The database was not reverted. A person must check whether the failed release added migrations and that the target version works with this schema."
      elif [[ -n "${added}" ]]; then
        echo
        echo "The failed release added Flyway migrations that the target version lacks:"
        echo
        while read -r f; do echo "- \`${f}\`"; done <<<"${added}"
        echo
        echo "The database was not reverted. A person must check that the target version works with this schema."
      fi
    fi
    ;;
  *)
    echo "usage: render-incident.sh body|labels" >&2
    exit 1
    ;;
esac
