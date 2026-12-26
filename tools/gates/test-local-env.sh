#!/usr/bin/env bash
# Tests deploy/local-env.sh: a random password, private, written once. Run from the repo root.
set -euo pipefail
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
fail() { echo "FAIL: $*"; exit 1; }
deploy/local-env.sh "${tmp}/a" >"${tmp}/log"
deploy/local-env.sh "${tmp}/b" >/dev/null
grep -qE '^DB_PASSWORD=[0-9a-f]{48}$' "${tmp}/a" || fail "no password written"
cmp -s "${tmp}/a" "${tmp}/b" && fail "two machines got the same password"
[[ "$(stat -c %a "${tmp}/a")" == 600 ]] || fail "others can read the file"
grep -qF "$(cut -d= -f2 "${tmp}/a")" "${tmp}/log" && fail "the password is printed"
before=$(cat "${tmp}/a")
deploy/local-env.sh "${tmp}/a"
[[ "$(cat "${tmp}/a")" == "${before}" ]] || fail "a second run changed the password"
git check-ignore -q deploy/.env || fail "deploy/.env must be ignored by git"
echo "the local database password is random and stays private"
