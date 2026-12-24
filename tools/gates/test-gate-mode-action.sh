#!/usr/bin/env bash
# The gate-mode composite action and its callers (spec 015). Composite actions cannot read the
# vars context, so callers pass the variables in; each gate must get its own override.
# shellcheck disable=SC2016  # literal ${{ }} and ${VAR} text matched in files, not expansions
set -euo pipefail

action=".github/actions/gate-mode/action.yml"
fail() {
  echo "FAIL: $*"
  exit 1
}

grep -q '\${{ *vars\.' "${action}" && fail "${action} reads vars, which composite actions cannot"

callers=0
while IFS= read -r wf; do
  # Each use: the gate name and the two inputs on the following lines.
  while IFS=$'\t' read -r gate global override; do
    callers=$((callers + 1))
    want="vars.GATE_MODE_$(tr '[:lower:]' '[:upper:]' <<<"${gate}")"
    [[ "${global}" == *"vars.GATE_MODE }}"* ]] || fail "${wf} (${gate}): global must be vars.GATE_MODE"
    [[ "${override}" == *"${want} }}"* ]] || fail "${wf} (${gate}): override must be ${want}"
  done < <(awk '/uses: \.\/\.github\/actions\/gate-mode/ {on=1; g=""; gl=""; o=""; next}
      on && /gate:/ {g=$2} on && /global:/ {gl=$0} on && /override:/ {o=$0}
      on && g != "" && gl != "" && o != "" {print g "\t" gl "\t" o; on=0}' "${wf}")
done < <(grep -l 'actions/gate-mode' .github/workflows/*.yml)
uses=$(grep -c 'uses: \./\.github/actions/gate-mode' .github/workflows/*.yml | awk -F: '{n+=$2} END {print n}')
((callers > 0 && callers == uses)) || fail "parsed ${callers} of ${uses} gate-mode uses: each needs gate, global and override inputs"

# The action resolves each gate from its own override (run the action's script body locally).
run_action() {
  GATE="$1" GATE_MODE="$2" OVERRIDE="$3" bash -c '
    env "GATE_MODE_${GATE^^}=${OVERRIDE}" tools/gates/resolve-mode.sh "${GATE}"'
}
[[ "$(run_action merge shadow "")" == shadow ]] || fail "global value is used when there is no override"
[[ "$(run_action merge shadow agent)" == agent ]] || fail "the override wins"
[[ "$(run_action deploy "" "")" == human ]] || fail "unset resolves to human"
run_action merge bogus "" >/dev/null 2>&1 && fail "an invalid value must fail resolution (the action then uses human)"
grep -q 'env "GATE_MODE_${GATE^^}=${OVERRIDE}"' "${action}" || fail "the action's resolve line changed; update this test"

echo "gate-mode action and its ${callers} callers are wired correctly"
