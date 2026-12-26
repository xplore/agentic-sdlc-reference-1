#!/usr/bin/env bash
# No script may pipe into `grep -q`. grep stops at its first match, the command before it is killed
# while still writing, and with pipefail a match is then sometimes reported as a failure.
# Use grep -q ... <<<"$(command)" instead. Run from the repo root.
set -euo pipefail
pattern='(^|[^|])\|[[:space:]]*grep[^|]* (-[a-zA-Z]*q|--quiet)'

# The pattern itself: finds the bad forms, and leaves the good ones alone.
bad=$(grep -cE "${pattern}" <<<$'job x | grep -q y\n  | grep -vqE z\na | b | grep -F -q c')
good=$(grep -cE "${pattern}" <<<$'x || grep -q y f\ngrep -q y <<<"$(a | b)"\na | grep -c b' || true)
[[ "${bad}" == 3 && "${good}" == 0 ]] || { echo "FAIL: the pattern found ${bad} of 3 bad forms and ${good} good ones"; exit 1; }

# A pipe at the end of a line and grep -q on the next is the same mistake.
split='[^|]\|[[:space:]]*\\?\n[[:space:]]*grep[^|\n]* (-[a-zA-Z]*q|--quiet)'
grep -qPz "${split}" <<<$'a |\n  grep -q b' || { echo "FAIL: the split form is not found"; exit 1; }
! grep -qPz "${split}" <<<$'a ||\n  grep -q b' || { echo "FAIL: || on the line before is not a pipe"; exit 1; }
if found=$(grep -rlPz "${split}" --include='*.sh' --include='*.yml' --exclude="$(basename "$0")" tools .github .claude); then
  echo "FAIL: a pipe into grep -q split over two lines, in: ${found}"
  exit 1
fi

if found=$(grep -rnE "${pattern}" --include='*.sh' --include='*.yml' --exclude="$(basename "$0")" tools .github .claude); then
  echo "FAIL: piped into grep -q; use grep -q ... <<<\"\$(command)\""
  echo "${found}"
  exit 1
fi
echo "no script pipes into grep -q"
