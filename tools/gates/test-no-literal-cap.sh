#!/usr/bin/env bash
# Fails if a gate script hard-codes the daily merge cap instead of using limits.sh (spec 020). Run from the repo root.
set -uo pipefail
cd tools/gates || exit 2
failures=0
# shellcheck source=limits.sh disable=SC1091
source ./limits.sh
cap="${DAILY_MERGE_CAP}"
hits=""
for f in ./*.sh; do
  case "${f}" in ./test-*|./limits.sh) continue ;; esac
  # The cap's value as a comparison operand, or in "cap N" text.
  found=$(grep -nE "(>=|<=|<|>|-ge|-lt|-gt|-le)[[:space:]]*${cap}([^0-9]|\$)|[Cc]ap[[:space:]=:]+${cap}([^0-9]|\$)" "${f}" || true)
  [[ -n "${found}" ]] && hits+="${f}: ${found}"$'\n'
done
if [[ -n "${hits}" ]]; then echo "FAIL literal cap ${cap} found:"; echo "${hits}"; failures=1; else echo "ok   no literal cap outside limits.sh"; fi
((failures == 0))
