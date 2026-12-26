#!/usr/bin/env bash
# Every agent job must fail when its agent stops without a result (#78): a refused command makes an
# agent give up, and the action still reports success. Run from the repo root.
# shellcheck disable=SC2016  # literal ${{ }} and ${VAR} text matched in files, not expansions
set -euo pipefail
fail() {
  echo "FAIL: $*"
  exit 1
}

agents=0
while IFS= read -r wf; do
  # Tag mode: the action itself keeps a comment with the agent's progress and result.
  [[ "${wf}" == */agent-mention.yml ]] && continue
  grep -qE '^      - name: Fail if the agent ' "${wf}" || fail "${wf} has no check that its agent finished"
  agents=$((agents + 1))
done < <(grep -l 'uses: anthropics/claude-code-action@' .github/workflows/agent-*.yml)
((agents >= 8)) || fail "found only ${agents} agent workflows"

action=.github/actions/agent-finished/action.yml
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
sed -n '/^      run: |$/,$p' "${action}" | sed '1d; s/^        //' >"${tmp}/script.sh"
[[ -s "${tmp}/script.sh" ]] || fail "could not read the script from ${action}"
mkdir "${tmp}/bin"
# The stub applies the action's own --jq filter to canned data.
cat >"${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
[[ -n "${GH_FAIL:-}" ]] && exit 1
case "$2" in
  *"/issues/7/comments?since=2026-01-02T00:00:00Z"*) data="${COMMENTS}" ;;
  *"/pulls?state=all"*) data="${PULLS}" ;;
  *) echo "unexpected: $*" >&2; exit 98 ;;
esac
jq -r "$4" <<<"${data}"
STUB
chmod +x "${tmp}/bin/gh"
bot='{"user":{"login":"claude[bot]"}}'
person='{"user":{"login":"alice"}}'
new='{"created_at":"2026-01-02T00:05:00Z","head":{"ref":"claude/7-x"}}'
old='{"created_at":"2026-01-01T00:00:00Z","head":{"ref":"claude/7-x"}}'
other='{"created_at":"2026-01-02T00:05:00Z","head":{"ref":"claude/77-x"}}'

# expect <pass|fail> <description> <comments> <pulls> <wanted> <prefix>
expect() {
  local got=pass
  env PATH="${tmp}/bin:${PATH}" COMMENTS="$3" PULLS="$4" WANTED="$5" PREFIX="$6" NUMBER="${NUMBER-7}" \
    SINCE=2026-01-02T00:00:00Z GITHUB_REPOSITORY=o/r bash -eo pipefail "${tmp}/script.sh" >"${tmp}/log" 2>&1 || got=fail
  [[ "${got}" == "$1" ]] || { cat "${tmp}/log"; fail "$2: expected $1, got ${got}"; }
  echo "ok   $2"
}
expect fail "nothing left behind" "[]" "[]" 1 ""
expect fail "only a person commented" "[${person}]" "[]" 1 ""
expect pass "one comment by the agent" "[${person},${bot}]" "[]" 1 ""
expect fail "only the 'started' comment" "[${bot}]" "[]" 2 claude/7-
expect pass "started and finished comments" "[${bot},${bot}]" "[]" 2 claude/7-
expect pass "a new pull request" "[${bot}]" "[${new}]" 2 claude/7-
expect fail "an older pull request" "[${bot}]" "[${old}]" 2 claude/7-
expect fail "another issue's pull request" "[${bot}]" "[${other}]" 2 claude/7-
NUMBER="" expect fail "no issue number" "[${bot}]" "[]" 1 ""
GH_FAIL=1 expect fail "unreadable comments" "[${bot}]" "[]" 1 ""
echo "every agent job checks that its agent finished (${agents} workflows)"
