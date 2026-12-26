#!/usr/bin/env bash
# Short curl-only load against a running TaskFlow, for deploy/memory-check.sh (#122).
# Writes "<HTTP status> <curl exit code>" per request to <out-dir>/codes.<worker>.
# Usage: deploy/memory-load.sh <base-url> <out-dir> <duration-seconds> <workers>
set -uo pipefail

base_url="${1:?base url required}"
base_url="${base_url%/}"
out_dir="${2:?output directory required}"
duration="${3:?duration in seconds required}"
workers="${4:?worker count required}"

# Say which protocol is allowed: the check talks to a loopback port published by Docker.
curl_opts=(-s -w '%{http_code} %{exitcode}\n' --max-time 10 --proto '=http,https')

# One curl call sends a batch over one kept-alive connection. With a connection per request, Docker's
# port proxy ran out of its 28,232 outgoing ports within a minute, and later requests got no answer.
batch=()
for _ in $(seq 10); do
  for path in "/api/tasks" "/api/tasks?q=task" "/actuator/health"; do
    batch+=(-o /dev/null "${base_url}${path}")
  done
done

end=$((SECONDS + duration))
# Creates are paced on worker 1 (about 20/min) to stay under the create rate limit, so 429s stay rare.
worker() {
  local n=$1 i=0 last_create=0
  while ((SECONDS < end)); do
    i=$((i + 1))
    curl "${curl_opts[@]}" "${batch[@]}" >>"${out_dir}/codes.${n}"
    if ((n == 1 && SECONDS - last_create >= 3)); then
      last_create=${SECONDS}
      curl "${curl_opts[@]}" -o /dev/null -X POST "${base_url}/api/tasks" \
        -H 'Content-Type: application/json' -d "{\"title\":\"task ${i}\"}" >>"${out_dir}/codes.${n}"
    fi
  done
}
for n in $(seq "${workers}"); do worker "${n}" & done
wait
