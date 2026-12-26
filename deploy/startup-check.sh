#!/usr/bin/env bash
# Measures the cold start of an image (spec 022, #126): seconds from `docker run` to the first 200 on
# /actuator/health/readiness, repeated RUNS times, curl only. Also asserts AC3 (no OTel agent by default)
# and AC5 (first GET /api/tasks after readiness answers 2xx in under 10 s).
# Usage: deploy/startup-check.sh <image>
# Env: RUNS (default 3), CPUS (default 0.5), MEMORY (default 512m), TIMEOUT (s to wait, default 600),
#      RUN_ENV (extra "-e K=V" words for docker run, no spaces inside a word; skips the AC3 check),
#      QUIET=1 (print only the median in seconds).
# Needs Docker.
# shellcheck disable=SC2329  # cleanup runs from the EXIT trap
set -uo pipefail

image="${1:?usage: startup-check.sh <image>}"
runs="${RUNS:-3}"
cpus="${CPUS:-0.5}"
memory="${MEMORY:-512m}"
timeout_s="${TIMEOUT:-600}"
run_id="startup-$$"
net="${run_id}-net"
status=0

cleanup() {
  docker rm -f "${run_id}-app" "${run_id}-db" >/dev/null 2>&1
  docker network rm "${net}" >/dev/null 2>&1
}
trap cleanup EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
say() { [[ "${QUIET:-}" == 1 ]] || echo "$@" >&2; }

docker network create "${net}" >/dev/null || fail "cannot create network"
docker run -d --name "${run_id}-db" --network "${net}" \
  -e POSTGRES_DB=taskflow -e POSTGRES_USER=taskflow -e POSTGRES_PASSWORD=taskflow \
  public.ecr.aws/docker/library/postgres:16-alpine >/dev/null || fail "cannot start postgres"
db_ready=0
for _ in $(seq 60); do
  docker exec "${run_id}-db" pg_isready -U taskflow >/dev/null 2>&1 && { db_ready=1; break; }
  sleep 1
done
((db_ready)) || fail "postgres did not become ready within 60 s"

times=()
for i in $(seq "${runs}"); do
  # A fresh schema each run, so every run starts from an empty database like a first deploy.
  docker exec "${run_id}-db" psql -U taskflow -d taskflow -qc "DROP SCHEMA IF EXISTS public CASCADE; CREATE SCHEMA public" >/dev/null 2>&1
  docker rm -f "${run_id}-app" >/dev/null 2>&1
  start=$(date +%s.%N)
  # shellcheck disable=SC2086  # RUN_ENV is deliberately word-split
  docker run -d --name "${run_id}-app" --network "${net}" -p 127.0.0.1::8080 \
    --memory="${memory}" --memory-swap="${memory}" --cpus="${cpus}" \
    -e DATABASE_URL="jdbc:postgresql://${run_id}-db:5432/taskflow" \
    -e DATABASE_USERNAME=taskflow -e DATABASE_PASSWORD=taskflow \
    ${RUN_ENV:-} "${image}" >/dev/null || fail "cannot start the app"
  published=$(docker port "${run_id}-app" 8080/tcp | head -1)
  [[ "${published}" =~ ^127\.0\.0\.1:([0-9]+)$ ]] || fail "cannot find the published port (got '${published}')"
  base="http://127.0.0.1:${BASH_REMATCH[1]}"

  ready=0
  deadline=$((SECONDS + timeout_s))
  while ((SECONDS < deadline)); do
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 --proto '=http' "${base}/actuator/health/readiness")
    [[ "${code}" == 200 ]] && { ready=1; break; }
    sleep 0.2
  done
  end=$(date +%s.%N)
  ((ready)) || { docker logs "${run_id}-app" 2>&1 | tail -30; fail "run ${i}: not ready within ${timeout_s} s"; }
  secs=$(awk -v a="${start}" -v b="${end}" 'BEGIN { printf "%.1f", b - a }')
  times+=("${secs}")
  say "run ${i}: ready after ${secs} s"

  # AC5: the first request that reads the database.
  first=$(curl -s -o /dev/null -w '%{http_code} %{time_total}' --max-time 30 --proto '=http' "${base}/api/tasks")
  read -r code total <<<"${first}"
  say "run ${i}: first GET /api/tasks -> ${code} in ${total} s"
  if [[ "${code}" != 2* ]] || ! awk -v t="${total}" 'BEGIN { exit !(t < 10) }'; then
    echo "FAIL AC5: first GET /api/tasks gave ${code} in ${total} s (need 2xx under 10 s)" >&2
    status=1
  fi

  # AC3: the OpenTelemetry agent is not attached unless someone asks for it.
  if [[ -z "${RUN_ENV:-}" ]]; then
    args=$(docker exec "${run_id}-app" sh -c 'tr "\0" " " </proc/1/cmdline' 2>/dev/null)
    if [[ "${args}" == *javaagent* || "${args}" == *opentelemetry* ]]; then
      echo "FAIL AC3: the OTel agent is attached: ${args}" >&2
      status=1
    fi
  fi
done

median=$(printf '%s\n' "${times[@]}" | sort -n | awk '{ v[NR] = $1 } END { print (NR % 2) ? v[(NR + 1) / 2] : (v[NR / 2] + v[NR / 2 + 1]) / 2 }')
if [[ "${QUIET:-}" == 1 ]]; then echo "${median}"; else echo "median=${median} runs=${times[*]}"; fi
exit "${status}"
