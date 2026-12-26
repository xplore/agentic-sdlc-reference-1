#!/usr/bin/env bash
# shellcheck disable=SC2016  # check() evals single-quoted conditions on purpose
# Tests the JVM flags baked into the image (#122): AC1 caps fit 512 MB, AC4 OOM exits non-zero,
# AC5 JAVA_TOOL_OPTIONS / JDK_JAVA_OPTIONS overrides. Needs Docker. Usage: deploy/test-memory-check.sh <image>
# shellcheck disable=SC2034  # env_opts and oom_log are read by check() through eval
set -uo pipefail

image="${1:?usage: test-memory-check.sh <image>}"
# Threads the sum allows for: the measured peak (46) plus room to vary. memory-check.sh fails above it.
# Keep in sync with MAX_THREADS there and with docs/guides/jvm-memory.md.
budgeted_threads=60
limit_mb=512
headroom_mb=64
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

# Prints the JVM's final flag values for the image, with extra docker args before the image.
flags() { docker run --rm --memory=512m --entrypoint java "$@" -XX:+PrintFlagsFinal -version 2>&1; }
flag() { awk -v n="$1" '$2 == n { print $4 }' <<<"$2"; }

out=$(flags "${image}")
heap=$(flag MaxHeapSize "${out}")
meta=$(flag MaxMetaspaceSize "${out}")
code=$(flag ReservedCodeCacheSize "${out}")
direct=$(flag MaxDirectMemorySize "${out}")
stack_kb=$(flag ThreadStackSize "${out}")
env_opts=$(docker image inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "${image}" | grep '^JAVA_TOOL_OPTIONS=')

# AC1: explicit caps (not JVM defaults), and their sum plus headroom fits the limit.
check "heap, metaspace, stack and direct memory are set explicitly" \
  '[[ "${env_opts}" == *-Xmx* && "${env_opts}" == *-XX:MaxMetaspaceSize=* && "${env_opts}" == *-Xss* && "${env_opts}" == *-XX:MaxDirectMemorySize=* && "${env_opts}" == *-XX:ReservedCodeCacheSize=* ]]'
sum_mb=$(( (heap + meta + code + direct) / 1048576 + budgeted_threads * stack_kb / 1024 ))
echo "     caps: heap=$((heap >> 20)) metaspace=$((meta >> 20)) code=$((code >> 20)) direct=$((direct >> 20)) stacks=${budgeted_threads}x${stack_kb}K sum=${sum_mb}MB"
check "caps + ${headroom_mb} MB headroom <= ${limit_mb} MB" '((sum_mb + headroom_mb <= limit_mb))'

# AC4: a real OutOfMemoryError ends the process with a non-zero code. JDK_JAVA_OPTIONS keeps the
# image's own -XX:+ExitOnOutOfMemoryError. A small heap makes startup run out of memory.
name="memtest-oom-$$"
trap 'docker rm -f "${name}" >/dev/null 2>&1' EXIT
docker run -d --name "${name}" --memory=512m -e JDK_JAVA_OPTIONS=-Xmx8m "${image}" >/dev/null
code_exit=$(timeout 120 docker wait "${name}" 2>/dev/null || echo timeout)
check "OutOfMemoryError exits non-zero (exit=${code_exit})" '[[ "${code_exit}" =~ ^[0-9]+$ && "${code_exit}" != 0 ]]'
# Read the log first: piped into grep -q, docker logs can die of SIGPIPE and pipefail reports a failure.
oom_log=$(docker logs "${name}" 2>&1)
check "the exit came from an OutOfMemoryError" 'grep -q OutOfMemoryError <<<"${oom_log}"'

# AC5: JDK_JAVA_OPTIONS adds to the image flags; JAVA_TOOL_OPTIONS replaces them.
out=$(flags -e JDK_JAVA_OPTIONS=-Xmx100m "${image}")
check "JDK_JAVA_OPTIONS override applies" '[[ "$(flag MaxHeapSize "${out}")" == $((100 * 1048576)) ]]'
check "JDK_JAVA_OPTIONS keeps the image memory flags" \
  '[[ "$(flag MaxMetaspaceSize "${out}")" == "${meta}" && "$(flag ExitOnOutOfMemoryError "${out}")" == true ]]'
out=$(flags -e JAVA_TOOL_OPTIONS=-Xmx100m "${image}")
check "JAVA_TOOL_OPTIONS override applies" '[[ "$(flag MaxHeapSize "${out}")" == $((100 * 1048576)) ]]'
check "JAVA_TOOL_OPTIONS replaces the image memory flags" '[[ "$(flag MaxMetaspaceSize "${out}")" != "${meta}" ]]'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all memory-flag cases passed"
