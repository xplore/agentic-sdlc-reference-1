#!/usr/bin/env bash
# Short curl-only load against a running TaskFlow, for deploy/memory-check.sh (#122).
# Writes one HTTP status code per line to <out-dir>/codes.<worker>.
# Usage: deploy/memory-load.sh <base-url> <out-dir> <duration-seconds> <workers>
set -uo pipefail

base_url="${1:?base url required}"
base_url="${base_url%/}"
out_dir="${2:?output directory required}"
duration="${3:?duration in seconds required}"
workers="${4:?worker count required}"

# Say which protocol is allowed: the check talks to a loopback port published by Docker.
curl_opts=(-s -o /dev/null -w '%{http_code}\n' --max-time 10 --proto '=http,https')

end=$((SECONDS + duration))
# Creates are paced on worker 1 (about 20/min) to stay under the create rate limit, so 429s stay rare.
worker() {
  local n=$1 i=0 last_create=0
  while ((SECONDS < end)); do
    i=$((i + 1))
    # One curl for three GETs reuses one connection. A new connection per request used up the
    # ephemeral ports (about 28k) within the minute and produced connection failures (000).
    curl "${curl_opts[@]}" "${base_url}/api/tasks" "${base_url}/api/tasks?q=task" \
      "${base_url}/actuator/health" >>"${out_dir}/codes.${n}"
    if ((n == 1 && SECONDS - last_create >= 3)); then
      last_create=${SECONDS}
      curl "${curl_opts[@]}" -X POST "${base_url}/api/tasks" \
        -H 'Content-Type: application/json' -d "{\"title\":\"task ${i}\"}" >>"${out_dir}/codes.${n}"
    fi
  done
}
for n in $(seq "${workers}"); do worker "${n}" & done
wait
