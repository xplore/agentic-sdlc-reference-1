#!/usr/bin/env bash
# Tests shadow-section.sh with canned JSON (spec 016 AC9, AC10). Run from the repo root.
set -uo pipefail
script="tools/metrics/shadow-section.sh"
failures=0
check() { if grep -q -- "$3" <<<"$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

canned='[
 {"state":"MERGED","labels":[],"decision":"approve","reworked":false},
 {"state":"MERGED","labels":[],"decision":"approve","reworked":true},
 {"state":"MERGED","labels":[],"decision":"request-changes","reworked":true},
 {"state":"CLOSED","labels":[],"decision":"escalate","reworked":false},
 {"state":"MERGED","labels":[],"decision":"escalate","reworked":false},
 {"state":"MERGED","labels":["needs-human"],"decision":"escalate","reworked":false},
 {"state":"OPEN","labels":[],"decision":"approve","reworked":false},
 {"state":"MERGED","labels":[],"decision":null,"reworked":false}
]'
out=$("${script}" <<<"${canned}")
check "approve: 2 decisions, 1 agreed (AC9)" "${out}" '^| approve | 2 | 1 |'
check "request-changes: 1 decision, 1 agreed (AC9)" "${out}" '^| request-changes | 1 | 1 |'
check "escalate: 3 decisions, 2 agreed (AC9)" "${out}" '^| escalate | 3 | 2 |'
check "total ignores open PRs and PRs without a comment (AC9)" "${out}" '^| Total | 6 | 4 (66%) |'

out=$("${script}" <<<'[{"state":"MERGED","labels":[],"decision":null,"reworked":false}]')
check "no shadow comments gives n/a (AC10)" "${out}" 'n/a'
out=$("${script}" <<<'[]')
check "empty window gives n/a (AC10)" "${out}" 'n/a'

if ((failures > 0)); then echo "${failures} case(s) failed"; exit 1; fi
echo "all shadow-metrics cases passed"
