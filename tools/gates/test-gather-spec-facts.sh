#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check() evals single-quoted conditions on purpose
# Tests gather-spec-facts.sh against a stubbed `gh` (spec 017 AC1, AC2). Run from the repo root.
set -uo pipefail

script="$PWD/tools/gates/gather-spec-facts.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

check "no write verbs or field flags (AC2)" \
  '! grep -Eq "(-X|--method)[ =]*(POST|PUT|PATCH|DELETE)|(^|[^a-z])gh (pr|issue|workflow|label) |gh api[^|]* (-f|-F|--field|--raw-field|--input)" "${script}"'

mkdir "${tmp}/bin"
cat >"${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"${GH_LOG}"
args="$*"
case "${args}" in
  *"--method"* | *"-X "* | *" -f "*) exit 99 ;;
  "api repos/o/r/pulls?state=closed"*) echo "[{\"number\":9,\"merged_at\":\"${NOW}\",\"updated_at\":\"${NOW}\",\"labels\":[]}]" ;;
  "api repos/o/r/pulls/9") echo '{"merged_by":{"login":"gk[bot]"}}' ;;
  "api repos/o/r/pulls/7/files"*) echo '[{"filename":"specs/099-x.md","status":"added"}]' ;;
  "api repos/o/r/pulls/7/commits"*) echo '[]' ;;
  "api repos/o/r/pulls/7") echo '{"head":{"sha":"abc","ref":"claude/76-spec-x"},"body":"Closes #76","additions":10,"deletions":0,"labels":[{"name":"agent-authored"}]}' ;;
  "api repos/o/r/commits/abc/check-runs"*) echo '{"check_runs":[{"name":"build","conclusion":"success","head_sha":"abc"}]}' ;;
  "api repos/o/r/pulls/7/reviews"*) echo '[{"user":{"login":"claude[bot]"},"body":"<!-- review-verdict: approve; blocking: 0; sha: abc -->","commit_id":"abc","submitted_at":"2026-12-24T12:00:00Z"}]' ;;
  "api repos/o/r/contents/specs?ref=main"*) echo '[]' ;;
  *) echo "unexpected gh call: ${args}" >&2; exit 98 ;;
esac
STUB
chmod +x "${tmp}/bin/gh"

NOW=$(date -u +%Y-%m-%dT%H:%M:%SZ)
export GH_LOG="${tmp}/log" GATEKEEPER_LOGIN="gk[bot]" NOW
out=$(PATH="${tmp}/bin:${PATH}" REQUIRED_CHECKS="build|lint" "${script}" o/r 7 2>"${tmp}/err")
code=$?
check "exits 0" '[[ ${code} == 0 ]] || { cat "${tmp}/err"; false; }'
check "every call is a plain gh api GET (AC2)" '! grep -qv "^api " "${GH_LOG}" && ! grep -Eq -- "--method|-X |-f " "${GH_LOG}"'
check "head sha, issue and spec file" '[[ "$(jq -c "[.head_sha, .linked_issue, .spec_file]" <<<"${out}")" == "[\"abc\",76,\"specs/099-x.md\"]" ]]'
check "changed paths and labels" '[[ "$(jq -c "[.changed_paths, .labels]" <<<"${out}")" == "[[\"specs/099-x.md\"],[\"agent-authored\"]]" ]]'
check "missing required check is reported as missing" '[[ "$(jq -r ".required_checks[] | select(.name==\"lint\") | .conclusion" <<<"${out}")" == missing ]]'
check "review parsed as clean on head sha (AC1)" '[[ "$(jq -c .review <<<"${out}")" == "{\"sha\":\"abc\",\"blocking\":0}" ]]'
check "autonomous_merges_today is counted (spec 020 AC1)" '[[ "$(jq .autonomous_merges_today <<<"${out}")" == 1 ]]'
PATH="${tmp}/bin:${PATH}" GATEKEEPER_LOGIN="" "${script}" o/r 7 >"${tmp}/o2" 2>/dev/null; code2=$?
check "count that cannot be determined: non-zero exit and no facts (spec 020 AC2)" '[[ ${code2} != 0 && ! -s "${tmp}/o2" ]]'
check "spec_files lists path, status and previous_filename" '[[ "$(jq -c .spec_files <<<"${out}")" == "[{\"path\":\"specs/099-x.md\",\"status\":\"added\",\"previous_filename\":null}]" ]]'
check "output satisfies the fact schema of check-spec-policy.sh (AC1)" \
  'echo "${out}" >"${tmp}/facts.json"; res=$(tools/gates/check-spec-policy.sh tools/gates/fixtures/spec/pass.md "${tmp}/facts.json" 2>/dev/null); [[ "$(jq ".items | length" <<<"${res}")" == 11 ]]'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all gather-spec-facts cases passed"
