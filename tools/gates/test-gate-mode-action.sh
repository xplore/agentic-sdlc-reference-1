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

# write includes read. Without either, the breaker is unreadable, and an agent gate would silently stay human.
while IFS= read -r wf; do
  grep -qE '^ +issues: (read|write)( |$)' "${wf}" || fail "${wf} uses gate-mode but grants no issues: read or write"
done < <(grep -l 'uses: \./\.github/actions/gate-mode' .github/workflows/*.yml)

# Run the action's own script against a stubbed issue list.
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
sed -n '/^      run: |$/,$p' "${action}" | sed '1d; s/^        //' >"${tmp}/script.sh"
[[ -s "${tmp}/script.sh" ]] || fail "could not read the script from ${action}"
mkdir "${tmp}/bin"
printf '#!/usr/bin/env bash\necho "${ISSUES}"\n' >"${tmp}/bin/gh"
chmod +x "${tmp}/bin/gh"

# mode_is <expected> <gate> <global> <override> [issues json] ; the action's log is in ${tmp}/log
mode_is() {
  : >"${tmp}/output"
  env -u GATE_MODE_SPEC -u GATE_MODE_MERGE -u GATE_MODE_DEPLOY PATH="${tmp}/bin:${PATH}" \
    ISSUES="${5-[]}" GATE="$2" GATE_MODE="$3" OVERRIDE="$4" GITHUB_REPOSITORY=o/r \
    GITHUB_OUTPUT="${tmp}/output" GITHUB_ACTION_PATH="${PWD}/.github/actions/gate-mode" \
    bash -eo pipefail "${tmp}/script.sh" >"${tmp}/log" 2>&1 || fail "the action failed for: $*"
  [[ "$(cat "${tmp}/output")" == "mode=$1" ]] || fail "expected $1, got '$(cat "${tmp}/output")' for: $*"
}
mode_is shadow merge shadow ""  # the global value is used when there is no override
mode_is agent merge shadow agent # the override wins
mode_is human deploy "" ""      # unset is human
mode_is human merge bogus ""
grep -q 'Gate mode invalid' "${tmp}/log" || fail "an invalid value must warn"
mode_is human merge agent "" '[{"number":1}]'
grep -q 'Circuit breaker' "${tmp}/log" || fail "an open breaker must warn"
mode_is human merge agent "" 'not json'
mode_is human merge human "" '[{"number":1}]'
grep -q '::warning' "${tmp}/log" && fail "no warning when the gate is human anyway"

echo "gate-mode action and its ${callers} callers are wired correctly"
