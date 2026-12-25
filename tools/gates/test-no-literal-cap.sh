#!/usr/bin/env bash
# Fails if a gate script hard-codes the daily merge cap instead of using limits.sh (spec 020). Run from the repo root.
# shellcheck disable=SC2016  # probe lines are literal shell snippets on purpose
set -uo pipefail
cd tools/gates || exit 2
failures=0
# shellcheck source=limits.sh disable=SC1091
source ./limits.sh
cap="${DAILY_MERGE_CAP}"
# Operand form: a comparison against the cap value. Equality operators only count on cap-related lines,
# because "== 5" alone is too common elsewhere to ban.
cmp_re="(>=|<=|<|>|-ge|-lt|-gt|-le)[[:space:]]*${cap}([^0-9]|\$)"
eq_re="(==|!=|-eq|-ne|=~)[[:space:]]*${cap}([^0-9]|\$)"
text_re="[Cc]ap[[:space:]=:]+${cap}([^0-9]|\$)"
cap_line_re="[Cc][Aa][Pp]"
scan() { # prints matching lines of file $1 with line numbers
  grep -nE "${cmp_re}|${text_re}" "$1" || true
  grep -niE "${cap_line_re}" "$1" | grep -E "${eq_re}" || true
}
# Self-test: the scanner must catch each operator form on a cap-related line.
probe="$(mktemp)"
for line in 'if ((count >= 5)); then' 'cap=5' '[[ "${daily_cap}" == 5 ]]' '[ "$cap_count" -eq 5 ]' '[ "$cap_count" -ge 5 ]'; do
  echo "${line}" >"${probe}"
  [[ -n "$(scan "${probe}")" ]] || { echo "FAIL scanner misses: ${line}"; failures=1; }
done
echo '[[ "$x" == 5 ]]' >"${probe}"
[[ -z "$(scan "${probe}")" ]] || { echo "FAIL scanner flags a non-cap line: == 5"; failures=1; }
rm -f "${probe}"
hits=""
for f in ./*.sh; do
  case "${f}" in ./test-*|./limits.sh) continue ;; esac
  found=$(scan "${f}")
  [[ -n "${found}" ]] && hits+="${f}: ${found}"$'\n'
done
if [[ -n "${hits}" ]]; then echo "FAIL literal cap ${cap} found:"; echo "${hits}"; failures=1; else echo "ok   no literal cap outside limits.sh"; fi
((failures == 0))
