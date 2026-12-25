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
  "api repos/o/r/pulls?state=closed"*) cat "${GH_MERGED}" ;;
  "api repos/o/r/pulls/9") echo '{"merged_by":{"login":"gk[bot]"}}' ;;
  "api repos/o/r/pulls/8") echo '{"merged_by":{"login":"someone"}}' ;;
  "api repos/o/r/pulls/7/files"*) echo '[{"filename":"app/Foo.java","status":"modified"},{"filename":"app/src/main/resources/db/migration/V9__x.sql","status":"added"}]' ;;
  "api repos/o/r/pulls/7/commits"*) echo '[{"commit":{"message":"feat: x","committer":{"date":"2026-12-24T10:00:00Z"}}},{"commit":{"message":"fix: y [ci-fix]","committer":{"date":"2026-12-24T11:00:00Z"}}}]' ;;
  "api repos/o/r/pulls/7") echo '{"head":{"sha":"abc","ref":"claude/75-x"},"body":"Closes #75","additions":100,"deletions":20,"labels":[{"name":"agent-authored"}]}' ;;
  "api repos/o/r/commits/abc/check-runs"*) echo '{"check_runs":[{"name":"build","conclusion":"success","head_sha":"abc"}]}' ;;
  "api repos/o/r/pulls/7/reviews"*) cat "${GH_REVIEWS}" ;;
  "api repos/o/r/contents/specs?ref=main"*) echo '[{"name":"016-x.md"}]' ;;
  "api repos/o/r/contents/specs/016-x.md"*) b64 'Issue | #75' ;;
  "api repos/o/r/contents/app/src/main/resources/db/migration/V9__x.sql"*) b64 'CREATE TABLE a (id int);' ;;
  *) echo "unexpected gh call: ${args}" >&2; exit 98 ;;
esac
STUB
chmod +x "${tmp}/bin/gh"

export GH_LOG="${tmp}/log" GH_REVIEWS="${tmp}/reviews.json" GH_MERGED="${tmp}/merged.json" GATEKEEPER_LOGIN="gk[bot]"
now=$(date -u +%Y-%m-%dT%H:%M:%SZ)
jq -n --arg n "${now}" '[{number:9,merged_at:$n,updated_at:$n,labels:[]},{number:8,merged_at:$n,updated_at:$n,labels:[]},{number:6,merged_at:$n,updated_at:$n,labels:[{name:"gate:auto"}]}]' >"${GH_MERGED}"
echo '[{"user":{"login":"claude[bot]"},"body":"✅ looks good","commit_id":"abc","submitted_at":"2026-12-24T12:00:00Z"}]' >"${GH_REVIEWS}"
out=$(PATH="${tmp}/bin:${PATH}" REQUIRED_CHECKS="build|lint" "${script}" o/r 7 2>"${tmp}/err")
code=$?
check "exits 0 (AC5)" '[[ ${code} == 0 ]] || { cat "${tmp}/err"; false; }'
check "every call is a plain gh api GET (AC5)" '! grep -qv "^api " "${GH_LOG}" && ! grep -Eq -- "--method|-X |-f " "${GH_LOG}"'
check "head sha and issue" '[[ "$(jq -r "[.head_sha, .linked_issue, .spec_merged] | @csv" <<<"${out}")" == "\"abc\",75,true" ]]'
check "changed lines and ci-fix count" '[[ "$(jq -c "[.changed_lines, .ci_fixer_attempts]" <<<"${out}")" == "[120,1]" ]]'
check "missing required check is reported as missing" '[[ "$(jq -r ".required_checks[] | select(.name==\"lint\") | .conclusion" <<<"${out}")" == missing ]]'
check "review parsed as clean on head sha" '[[ "$(jq -c .review <<<"${out}")" == "{\"sha\":\"abc\",\"blocking\":0}" ]]'
check "autonomous_merges_today is counted, not hard-coded (spec 020 AC1)" '[[ "$(jq .autonomous_merges_today <<<"${out}")" == 2 ]]'
echo 'garbage' >"${GH_MERGED}"
PATH="${tmp}/bin:${PATH}" "${script}" o/r 7 >"${tmp}/o2" 2>/dev/null; code2=$?
check "count that cannot be determined: non-zero exit and no facts (spec 020 AC2)" '[[ ${code2} != 0 && ! -s "${tmp}/o2" ]]'
jq -n '[]' >"${GH_MERGED}"
PATH="${tmp}/bin:${PATH}" GATEKEEPER_LOGIN="" "${script}" o/r 7 >"${tmp}/o2" 2>/dev/null; code2=$?
check "empty GATEKEEPER_LOGIN: non-zero exit and no facts (spec 020 AC2)" '[[ ${code2} != 0 && ! -s "${tmp}/o2" ]]'
jq -n --arg n "${now}" '[{number:9,merged_at:$n,updated_at:$n,labels:[]},{number:8,merged_at:$n,updated_at:$n,labels:[]},{number:6,merged_at:$n,updated_at:$n,labels:[{name:"gate:auto"}]}]' >"${GH_MERGED}"
check "migration content captured" '[[ "$(jq -r ".migrations[0]" <<<"${out}")" == "CREATE TABLE a (id int);" ]]'

# Verdict (Gate 1 decision on #75): only a claude[bot] PR review counts, its marker is parsed
# first, and the marker must name the commit GitHub recorded for that review.
# review_for <body> [commit_id] [login] prints the review fact for one review.
review_for() {
  jq -n --arg b "$1" --arg c "${2:-abc}" --arg u "${3:-claude[bot]}" \
    '[{user: {login: $u}, body: $b, commit_id: $c, submitted_at: "2026-12-24T12:00:00Z"}]' >"${GH_REVIEWS}"
  PATH="${tmp}/bin:${PATH}" REQUIRED_CHECKS="build" "${script}" o/r 7 2>/dev/null | jq -c .review
}
check "valid marker: approve, blocking 0, head sha" \
  '[[ "$(review_for "<!-- review-verdict: approve; blocking: 0; sha: abc -->")" == "{\"sha\":\"abc\",\"blocking\":0}" ]]'
check "review of an old commit reports that commit" \
  '[[ "$(review_for "<!-- review-verdict: approve; blocking: 0; sha: old1 -->" old1)" == "{\"sha\":\"old1\",\"blocking\":0}" ]]'
check "marker naming another commit than the review is no verdict" \
  '[[ "$(review_for "✅ <!-- review-verdict: approve; blocking: 0; sha: abc -->" old1)" == null ]]'
check "approve with blocking items is blocking" \
  '[[ "$(review_for "<!-- review-verdict: approve; blocking: 2; sha: abc -->")" == "{\"sha\":\"abc\",\"blocking\":2}" ]]'
check "changes and block verdicts are blocking even with blocking 0" \
  '[[ "$(review_for "<!-- review-verdict: changes; blocking: 0; sha: abc -->")" == "{\"sha\":\"abc\",\"blocking\":1}" && "$(review_for "<!-- review-verdict: block; blocking: 0; sha: abc -->")" == "{\"sha\":\"abc\",\"blocking\":1}" ]]'
check "malformed marker is no verdict, even with a ✅" \
  '[[ "$(review_for "✅ <!-- review-verdict: approve; blocking: x; sha: abc -->")" == null ]]'
check "marker wins over a contradicting emoji" \
  '[[ "$(review_for "✅ <!-- review-verdict: changes; blocking: 1; sha: abc -->")" == "{\"sha\":\"abc\",\"blocking\":1}" ]]'
check "no marker falls back to the emoji" \
  '[[ "$(review_for "✅ looks good")" == "{\"sha\":\"abc\",\"blocking\":0}" && "$(review_for "⚠️ changes suggested")" == "{\"sha\":\"abc\",\"blocking\":1}" ]]'
check "a review by anyone but claude[bot] is ignored" \
  '[[ "$(review_for "<!-- review-verdict: approve; blocking: 0; sha: abc -->" abc someone)" == null ]]'
check "a dismissed review is no verdict" \
  '[[ "$(jq -n "[{user:{login:\"claude[bot]\"},state:\"DISMISSED\",body:\"✅ <!-- review-verdict: approve; blocking: 0; sha: abc -->\",commit_id:\"abc\",submitted_at:\"2026-12-24T12:00:00Z\"}]" >"${GH_REVIEWS}"; PATH="${tmp}/bin:${PATH}" REQUIRED_CHECKS=build "${script}" o/r 7 2>/dev/null | jq -c .review)" == null ]]'
check "a dismissed newer review does not revive an older approve" \
  '[[ "$(jq -n "[{user:{login:\"claude[bot]\"},state:\"COMMENTED\",body:\"✅\",commit_id:\"abc\",submitted_at:\"2026-12-24T12:00:00Z\"},{user:{login:\"claude[bot]\"},state:\"DISMISSED\",body:\"❌\",commit_id:\"abc\",submitted_at:\"2026-12-24T13:00:00Z\"}]" >"${GH_REVIEWS}"; PATH="${tmp}/bin:${PATH}" REQUIRED_CHECKS=build "${script}" o/r 7 2>/dev/null | jq -c .review)" == null ]]'
check "the latest claude[bot] review wins" \
  '[[ "$(jq -n "[{user:{login:\"claude[bot]\"},body:\"✅\",commit_id:\"abc\",submitted_at:\"2026-12-24T13:00:00Z\"},{user:{login:\"claude[bot]\"},body:\"⚠️\",commit_id:\"abc\",submitted_at:\"2026-12-24T12:00:00Z\"}]" >"${GH_REVIEWS}"; PATH="${tmp}/bin:${PATH}" REQUIRED_CHECKS=build "${script}" o/r 7 2>/dev/null | jq -c .review)" == "{\"sha\":\"abc\",\"blocking\":0}" ]]'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all gather-facts cases passed"
