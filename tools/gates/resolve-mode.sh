#!/usr/bin/env bash
# Prints the effective mode (human | shadow | agent) for one gate (spec | merge | deploy).
# Order: GATE_MODE_<GATE> if set, else GATE_MODE if set, else human. Empty means "not set".
# Any invalid value exits 2 with no output: callers treat that as human (spec 015, #74).
set -euo pipefail

gate="${1:-}"
case "${gate}" in
  spec | merge | deploy) ;;
  *)
    echo "resolve-mode: unknown gate '${gate}' (expected spec, merge or deploy)" >&2
    exit 2
    ;;
esac

override_name="GATE_MODE_${gate^^}"
override="${!override_name:-}"
global="${GATE_MODE:-}"

check() {
  case "$2" in
    human | shadow | agent) ;;
    *)
      echo "resolve-mode: ${1}='${2}' is not human, shadow or agent" >&2
      exit 2
      ;;
  esac
}

if [[ -n "${override}" ]]; then
  check "${override_name}" "${override}"
  echo "${override}"
elif [[ -n "${global}" ]]; then
  check GATE_MODE "${global}"
  echo "${global}"
else
  echo human
fi
