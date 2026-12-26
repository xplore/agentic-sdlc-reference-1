#!/usr/bin/env bash
# Writes deploy/.env with a random password for the local database, once. Kept between runs, because
# Postgres stores the password in its volume. Never used by staging or production.
set -euo pipefail
file="${1:-$(cd "$(dirname "$0")" && pwd)/.env}"
[[ -s "${file}" ]] && exit 0
umask 077
password=$(od -An -N24 -tx1 /dev/urandom | tr -d ' \n')
[[ ${#password} == 48 ]] || { echo "could not make a random password" >&2; exit 1; }
echo "DB_PASSWORD=${password}" >"${file}"
echo "wrote ${file} (local database password)"
