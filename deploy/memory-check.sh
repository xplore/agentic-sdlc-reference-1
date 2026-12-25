#!/usr/bin/env bash
# Runs the image with --memory=512m against Postgres, applies a short curl-only load and asserts
# (#122): AC2 no OOM kill, no restart, no 5xx, >= 90% 2xx; AC3 cgroup memory.peak <= 460 MB.
# Usage: deploy/memory-check.sh <image>
# Env: DURATION (s, default 60), WORKERS (default 20), PEAK_LIMIT_MB (default 460),
#      APP_ENV (extra "-e K=V" words for docker run, no spaces inside a word),
#      JDK_OPTS (value added to JDK_JAVA_OPTIONS, e.g. -javaagent:/otel/opentelemetry-javaagent.jar),
#      PRINT_NMT=1 (measurement run: print JVM native memory summary at exit).
# Needs Docker and a cgroup v2 host (memory.peak, Linux 5.19+).
# shellcheck disable=SC2329  # cleanup runs from the EXIT trap
set -uo pipefail

image="${1:?usage: memory-check.sh <image>}"
duration="${DURATION:-60}"
workers="${WORKERS:-20}"
limit_mb="${PEAK_LIMIT_MB:-460}"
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
for _ in $(seq 60); do
  docker exec "${run_id}-db" pg_isready -U taskflow >/dev/null 2>&1 && break
  sleep 1
done

jdk_opts="${JDK_OPTS:-}"
[[ "${PRINT_NMT:-}" == 1 ]] && jdk_opts+=" -XX:+UnlockDiagnosticVMOptions -XX:NativeMemoryTracking=summary -XX:+PrintNMTStatistics"
nmt=()
[[ -n "${jdk_opts// /}" ]] && nmt=(-e "JDK_JAVA_OPTIONS=${jdk_opts}")
# shellcheck disable=SC2086  # APP_ENV is deliberately word-split
docker run -d --name "${run_id}-app" --network "${net}" --memory=512m --memory-swap=512m \
  -e DATABASE_URL="jdbc:postgresql://${run_id}-db:5432/taskflow" \
  -e DATABASE_USERNAME=taskflow -e DATABASE_PASSWORD=taskflow \
  "${nmt[@]}" ${APP_ENV:-} "${image}" >/dev/null || fail "cannot start the app"
ip=$(docker inspect -f "{{(index .NetworkSettings.Networks \"${net}\").IPAddress}}" "${run_id}-app")
base="http://${ip}:8080"

ready=0
for _ in $(seq 120); do
  [[ "$(curl -s -o /dev/null -w '%{http_code}' "${base}/actuator/health/readiness")" == 200 ]] && { ready=1; break; }
  sleep 1
done
((ready)) || { docker logs "${run_id}-app" 2>&1 | tail -30; fail "app did not become ready"; }

# One worker per slot; each appends one HTTP status code per line. Creates are paced on one
# worker (about 20/min) to stay under the create rate limit, so 429s stay rare.
end=$((SECONDS + duration))
worker() {
  local n=$1 i=0 last_create=0
  while ((SECONDS < end)); do
    i=$((i + 1))
    case $((i % 3)) in
      0) path="/api/tasks" ;;
      1) path="/api/tasks?q=task" ;;
      2) path="/actuator/health" ;;
    esac
    curl -s -o /dev/null -w '%{http_code}\n' --max-time 10 "${base}${path}" >>"${tmp}/codes.${n}"
    if ((n == 1 && SECONDS - last_create >= 3)); then
      last_create=${SECONDS}
      curl -s -o /dev/null -w '%{http_code}\n' --max-time 10 -X POST "${base}/api/tasks" \
        -H 'Content-Type: application/json' -d "{\"title\":\"task ${i}\"}" >>"${tmp}/codes.${n}"
    fi
  done
}
# The thread count feeds the stack-size term of the AC1 sum, so record its peak.
sample_threads() {
  while ((SECONDS < end)); do
    docker exec "${run_id}-app" sh -c 'sed -n "s/^Threads:[[:space:]]*//p" /proc/1/status' >>"${tmp}/threads" 2>/dev/null
    sleep 2
  done
}
sample_threads &
for n in $(seq "${workers}"); do worker "${n}" & done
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
echo "requests=${total} 2xx=${ok} non-2xx-or-4xx-or-5xx=${bad} peak=${peak_mb}MB limit=${limit_mb}MB state=${state} peak-threads=${max_threads:-unknown}"
sort "${tmp}/all" | uniq -c | sed 's/^/  /'

status=0
read -r oom restarts running <<<"${state}"
[[ "${oom}" == false && "${restarts}" == 0 && "${running}" == true ]] || { echo "FAIL AC2: OOMKilled=${oom} restarts=${restarts} running=${running}"; status=1; }
((total >= workers)) || { echo "FAIL AC2: load too small (${total} requests)"; status=1; }
((bad == 0)) || { echo "FAIL AC2: ${bad} request(s) got 5xx or no answer"; status=1; }
((total > 0 && ok * 100 >= total * 90)) || { echo "FAIL AC2: only ${ok}/${total} requests got 2xx (need 90%)"; status=1; }
((peak_mb <= limit_mb)) || { echo "FAIL AC3: peak ${peak_mb} MB exceeds ${limit_mb} MB"; status=1; }

if [[ "${PRINT_NMT:-}" == 1 ]]; then
  docker stop -t 30 "${run_id}-app" >/dev/null
  docker logs "${run_id}-app" 2>&1 | sed -n '/Native Memory Tracking/,$p'
fi
((status == 0)) && echo "memory check passed"
exit "${status}"
