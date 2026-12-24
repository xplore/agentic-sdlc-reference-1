#!/usr/bin/env bash
# shellcheck disable=SC2016,SC2034  # check() evals single-quoted conditions on purpose
# Tests gather-facts.sh against a stubbed `gh` (spec 016 AC5). Run from the repo root.
set -uo pipefail

script="$PWD/tools/gates/gather-facts.sh"
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

# Static: the only gh verb is `gh api` and no write method or field flags appear.
check "only read-only gh api calls (AC5)" \
  '! grep -Eq "(-X|--method)[ =]*(POST|PUT|PATCH|DELETE)|(^|[^a-z])gh (pr|issue|workflow|label) |gh api[^|]* (-f|-F|--field|--raw-field|--input)" "${script}"'

mkdir "${tmp}/bin"
cat >"${tmp}/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"${GH_LOG}"
args="$*"
b64() { printf '%s' "$1" | base64 -w0; }
case "${args}" in
  *"--method"* | *"-X "* | *" -f "*) exit 99 ;;
  "api repos/o/r/pulls/7/files"*) echo '[{"filename":"app/Foo.java","status":"modified"},{"filename":"app/src/main/resources/db/migration/V9__x.sql","status":"added"}]' ;;
  "api repos/o/r/pulls/7/commits"*) echo '[{"commit":{"message":"feat: x","committer":{"date":"2026-12-24T10:00:00Z"}}},{"commit":{"message":"fix: y [ci-fix]","committer":{"date":"2026-12-24T11:00:00Z"}}}]' ;;
  "api repos/o/r/pulls/7") echo '{"head":{"sha":"abc","ref":"claude/75-x"},"body":"Closes #75","additions":100,"deletions":20,"labels":[{"name":"agent-authored"}]}' ;;
  "api repos/o/r/commits/abc/check-runs"*) echo '{"check_runs":[{"name":"build","conclusion":"success","head_sha":"abc"}]}' ;;
  "api repos/o/r/issues/7/comments"*) echo '[{"body":"✅ looks good","created_at":"2026-12-24T12:00:00Z"}]' ;;
  "api repos/o/r/contents/specs?ref=main"*) echo '[{"name":"016-x.md"}]' ;;
  "api repos/o/r/contents/specs/016-x.md"*) b64 'Issue | #75' ;;
  "api repos/o/r/contents/app/src/main/resources/db/migration/V9__x.sql"*) b64 'CREATE TABLE a (id int);' ;;
  *) echo "unexpected gh call: ${args}" >&2; exit 98 ;;
esac
STUB
chmod +x "${tmp}/bin/gh"

export GH_LOG="${tmp}/log"
out=$(PATH="${tmp}/bin:${PATH}" REQUIRED_CHECKS="build|lint" "${script}" o/r 7 2>"${tmp}/err")
code=$?
check "exits 0 (AC5)" '[[ ${code} == 0 ]] || { cat "${tmp}/err"; false; }'
check "every call is a plain gh api GET (AC5)" '! grep -qv "^api " "${GH_LOG}" && ! grep -Eq -- "--method|-X |-f " "${GH_LOG}"'
check "head sha and issue" '[[ "$(jq -r "[.head_sha, .linked_issue, .spec_merged] | @csv" <<<"${out}")" == "\"abc\",75,true" ]]'
check "changed lines and ci-fix count" '[[ "$(jq -c "[.changed_lines, .ci_fixer_attempts]" <<<"${out}")" == "[120,1]" ]]'
check "missing required check is reported as missing" '[[ "$(jq -r ".required_checks[] | select(.name==\"lint\") | .conclusion" <<<"${out}")" == missing ]]'
check "review parsed as clean on head sha" '[[ "$(jq -c .review <<<"${out}")" == "{\"sha\":\"abc\",\"blocking\":0}" ]]'
check "migration content captured" '[[ "$(jq -r ".migrations[0]" <<<"${out}")" == "CREATE TABLE a (id int);" ]]'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all gather-facts cases passed"
