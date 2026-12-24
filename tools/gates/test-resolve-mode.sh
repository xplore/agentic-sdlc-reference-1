#!/usr/bin/env bash
# Table test for resolve-mode.sh (spec 015 AC1-AC4). Run from the repo root.
set -uo pipefail

script="tools/gates/resolve-mode.sh"
failures=0

# expect <description> <expected stdout> <expected exit> <gate> [VAR=value ...]
expect() {
  local desc="$1" want_out="$2" want_code="$3" gate="$4"
  shift 4
  local out code
  out=$(env -u GATE_MODE -u GATE_MODE_SPEC -u GATE_MODE_MERGE -u GATE_MODE_DEPLOY "$@" "${script}" "${gate}" 2>/dev/null)
  code=$?
  if [[ "${out}" == "${want_out}" && "${code}" == "${want_code}" ]]; then
    echo "ok   ${desc}"
  else
    echo "FAIL ${desc}: got '${out}' (exit ${code}), want '${want_out}' (exit ${want_code})"
    failures=$((failures + 1))
  fi
}

expect "override wins over global (AC1)" agent 0 merge GATE_MODE=human GATE_MODE_MERGE=agent
expect "override can be more human (AC1)" human 0 deploy GATE_MODE=agent GATE_MODE_DEPLOY=human
expect "empty override falls back to global (AC2)" shadow 0 spec GATE_MODE=shadow GATE_MODE_SPEC=
expect "unset override uses global (AC2)" agent 0 spec GATE_MODE=agent
expect "other gates' overrides are ignored (AC2)" shadow 0 spec GATE_MODE=shadow GATE_MODE_MERGE=agent
expect "nothing set means human (AC3)" human 0 merge
expect "empty global means human (AC3)" human 0 deploy GATE_MODE=
expect "wrong case is rejected (AC4)" "" 2 merge GATE_MODE=AGENT
expect "boolean is rejected (AC4)" "" 2 merge GATE_MODE=true
expect "bad override is rejected, no fallback (AC4)" "" 2 deploy GATE_MODE=human GATE_MODE_DEPLOY=yes
expect "unknown gate is rejected (AC4)" "" 2 release GATE_MODE=human
expect "missing gate is rejected (AC4)" "" 2 "" GATE_MODE=human

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all resolve-mode cases passed"
