#!/usr/bin/env bash
# Every text file must be stored with Unix line endings (lesson 5.35). Dependabot commits files without applying
# .gitattributes, and a file stored with CRLF shows as modified in every fresh clone.
# Run from the repo root.
set -euo pipefail

# Prints the tracked files stored with CRLF or mixed line endings. The first column of --eol describes the stored file.
stored_with_crlf() { git -C "$1" ls-files --eol | awk -F'\t' '$1 ~ /^i\/(crlf|mixed) / { print $2 }'; }

# The check itself must notice both kinds, and accept a checkout that has CRLF only in the working copy.
tmp=$(mktemp -d)
trap 'rm -rf "${tmp}"' EXIT
git init -q "${tmp}"
git -C "${tmp}" config core.autocrlf false
printf 'a\r\nb\r\n' >"${tmp}/crlf.cmd"
printf 'a\r\nb\n' >"${tmp}/mixed.txt"
printf 'a\nb\n' >"${tmp}/lf.cmd"
git -C "${tmp}" add .
printf 'a\r\nb\r\n' >"${tmp}/lf.cmd"
found=$(stored_with_crlf "${tmp}" | sort | xargs)
if [[ "${found}" != "crlf.cmd mixed.txt" ]]; then
  echo "FAIL the check itself is broken: expected 'crlf.cmd mixed.txt', found '${found}'"
  exit 1
fi
echo "ok   the check finds CRLF and mixed line endings"

bad=$(stored_with_crlf .)
if [[ -n "${bad}" ]]; then
  echo "FAIL stored with Windows line endings:"
  echo "${bad}"
  echo "Fix: git add --renormalize <file>, then commit."
  exit 1
fi
echo "ok   every text file is stored with Unix line endings"
