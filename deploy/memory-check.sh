#!/usr/bin/env bash
# Runs the image with --memory=512m against Postgres, applies a short curl-only load and asserts
# (#122): AC2 no OOM kill, no restart, no 5xx, >= 90% 2xx; AC3 cgroup memory.peak <= 460 MB.
# Usage: deploy/memory-check.sh <image>
# Env: DURATION (s, default 60), WORKERS (default 20), PEAK_LIMIT_MB (default 460),
#      APP_ENV (extra "-e K=V" words for docker run, no spaces inside a word),
#      JDK_OPTS (value added to JDK_JAVA_OPTIONS, e.g. -javaagent:/otel/opentelemetry-javaagent.jar),
#      MAX_THREADS (default 40, the thread term of the AC1 sum; raise it only with the OTel agent, which adds threads),
#      PRINT_NMT=1 (measurement run: print JVM native memory summary at exit).
# Needs Docker and a cgroup v2 host (memory.peak, Linux 5.19+).
# shellcheck disable=SC2329  # cleanup runs from the EXIT trap
set -uo pipefail

image="${1:?usage: memory-check.sh <image>}"
duration="${DURATION:-60}"
workers="${WORKERS:-20}"
limit_mb="${PEAK_LIMIT_MB:-460}"
max_threads_allowed="${MAX_THREADS:-40}"   # the thread term of the AC1 sum in test-memory-check.sh
run_id="memcheck-$$"
net="${run_id}-net"
tmp=$(mktemp -d)

cleanup() {
  [[ -n "${KEEP_LOGS:-}" ]] && docker logs "${run_id}-app" 2>&1 | tail -"${KEEP_LOGS}"
  docker rm -f "${run_id}-app" "${run_id}-db" >/dev/null 2>&1
  docker network rm "${net}" >/dev/null 2>&1
  rm -rf "${tmp}"
}
trap cleanup EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }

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

jdk_opts="${JDK_OPTS:-}"
[[ "${PRINT_NMT:-}" == 1 ]] && jdk_opts+=" -XX:+UnlockDiagnosticVMOptions -XX:NativeMemoryTracking=summary -XX:+PrintNMTStatistics"
nmt=()
[[ -n "${jdk_opts// /}" ]] && nmt=(-e "JDK_JAVA_OPTIONS=${jdk_opts}")
# shellcheck disable=SC2086  # APP_ENV is deliberately word-split
docker run -d --name "${run_id}-app" --network "${net}" -p 127.0.0.1::8080 --memory=512m --memory-swap=512m \
  -e DATABASE_URL="jdbc:postgresql://${run_id}-db:5432/taskflow" \
  -e DATABASE_USERNAME=taskflow -e DATABASE_PASSWORD=taskflow \
  "${nmt[@]}" ${APP_ENV:-} "${image}" >/dev/null || fail "cannot start the app"
# The load goes to a port Docker publishes on loopback only, so plain HTTP never leaves this machine.
published=$(docker port "${run_id}-app" 8080/tcp | head -1)
[[ "${published}" =~ ^127\.0\.0\.1:([0-9]+)$ ]] || fail "cannot find the published port (got '${published}')"
base="http://127.0.0.1:${BASH_REMATCH[1]}"

ready=0
for _ in $(seq 120); do
  [[ "$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 "${base}/actuator/health/readiness")" == 200 ]] && { ready=1; break; }
  sleep 1
done
((ready)) || { docker logs "${run_id}-app" 2>&1 | tail -30; fail "app did not become ready"; }

# The thread count feeds the stack-size term of the AC1 sum, so record its peak.
sample_threads() {
  while ((SECONDS < end)); do
    docker exec "${run_id}-app" sh -c 'sed -n "s/^Threads:[[:space:]]*//p" /proc/1/status' >>"${tmp}/threads" 2>/dev/null
    sleep 2
  done
}
end=$((SECONDS + duration))
sample_threads &
"$(dirname "$0")/memory-load.sh" "${base}" "${tmp}" "${duration}" "${workers}"
wait
max_threads=$(sort -n "${tmp}/threads" 2>/dev/null | tail -1)

state=$(docker inspect -f '{{.State.OOMKilled}} {{.RestartCount}} {{.State.Running}}' "${run_id}-app")
peak_bytes=$(docker exec "${run_id}-app" cat /sys/fs/cgroup/memory.peak 2>/dev/null) \
  || fail "cannot read cgroup memory.peak (needs cgroup v2)"
peak_mb=$((peak_bytes / 1024 / 1024))

cat "${tmp}"/codes.* >"${tmp}/all"
total=$(wc -l <"${tmp}/all")
ok=$(grep -c '^2' "${tmp}/all")
bad=$(grep -vc '^[1-4]' "${tmp}/all")   # 5xx and 000 (no answer)
echo "requests=${total} 2xx=${ok} non-2xx-or-4xx-or-5xx=${bad} peak=${peak_mb}MB limit=${limit_mb}MB state=${state} peak-threads=${max_threads:-unreadable}"
sort "${tmp}/all" | uniq -c | sed 's/^/  /'

status=0
read -r oom restarts running <<<"${state}"
[[ "${oom}" == false && "${restarts}" == 0 && "${running}" == true ]] || { echo "FAIL AC2: OOMKilled=${oom} restarts=${restarts} running=${running}"; status=1; }
((total >= workers)) || { echo "FAIL AC2: load too small (${total} requests)"; status=1; }
((bad == 0)) || { echo "FAIL AC2: ${bad} request(s) got 5xx or no answer"; status=1; }
((total > 0 && ok * 100 >= total * 90)) || { echo "FAIL AC2: only ${ok}/${total} requests got 2xx (need 90%)"; status=1; }
[[ "${max_threads}" =~ ^[0-9]+$ ]] || { echo "FAIL AC1: cannot read the thread count"; status=1; }
[[ "${max_threads}" =~ ^[0-9]+$ ]] && ((max_threads > max_threads_allowed)) && { echo "FAIL AC1: ${max_threads} threads, the sum assumes at most ${max_threads_allowed}"; status=1; }
((peak_mb <= limit_mb)) || { echo "FAIL AC3: peak ${peak_mb} MB exceeds ${limit_mb} MB"; status=1; }

if [[ "${PRINT_NMT:-}" == 1 ]]; then
  docker stop -t 30 "${run_id}-app" >/dev/null
  docker logs "${run_id}-app" 2>&1 | sed -n '/Native Memory Tracking/,$p'
fi
((status == 0)) && echo "memory check passed"
exit "${status}"
