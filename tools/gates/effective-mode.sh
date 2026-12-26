#!/usr/bin/env bash
# Prints the effective mode for one gate (spec 023 AC3): the flag value from resolve-mode.sh,
# forced to `human` when the flag is invalid or the circuit breaker is open or unreadable.
# Usage: GITHUB_REPOSITORY=o/r GH_TOKEN=... effective-mode.sh <spec|merge|deploy>
# Exits 0 with a mode for a valid gate; the reason for a fallback goes to stderr.
set -uo pipefail

gate="${1:-}"
here="$(dirname "${BASH_SOURCE[0]}")"

case "${gate}" in
  spec | merge | deploy) ;;
  *)
    echo "effective-mode: unknown gate" >&2
    exit 2
    ;;
esac

mode=$(bash "${here}/resolve-mode.sh" "${gate}") || {
  echo "effective-mode: flag invalid, using human" >&2
  echo human
  exit 0
}

if [[ "${mode}" == human ]]; then
  echo human
  exit 0
fi

state=$(bash "${here}/circuit-breaker.sh" "${GITHUB_REPOSITORY:-}") || state="unreadable"
if [[ "${state}" == closed ]]; then
  echo "${mode}"
else
  echo "effective-mode: breaker is ${state}, using human" >&2
  echo human
fi
