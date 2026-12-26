#!/usr/bin/env bash
# Compares the cold start of two images (spec 022, #126): median for before and after, then, at 0.5 CPU
# only, the after image with each candidate option on its own. At 0.5 CPU exits non-zero if the after
# median is not at least TARGET_PERCENT below the before median (AC1). At any CPU it exits non-zero if
# the after image fails AC3 or AC5. At any other CPUS it measures just before and after, one run each
# unless RUNS is set (the variants at 0.1 CPU made the job exceed its time limit).
# Usage: deploy/startup-compare.sh <before-image> <after-image>
# Env: CPUS (default 0.5), RUNS (default 3 at 0.5 CPU, 1 otherwise), TARGET_PERCENT (default 25).
set -uo pipefail

before="${1:?usage: startup-compare.sh <before-image> <after-image>}"
after="${2:?usage: startup-compare.sh <before-image> <after-image>}"
here="$(dirname "$0")"
export CPUS="${CPUS:-0.5}"
if [[ "${CPUS}" == "0.5" ]]; then export RUNS="${RUNS:-3}"; else export RUNS="${RUNS:-1}"; fi
target="${TARGET_PERCENT:-25}"
measure() { QUIET=1 "${here}/startup-check.sh" "$@"; }

echo "CPUS=${CPUS} RUNS=${RUNS}"
failed=0
b=$(measure "${before}") || echo "note: before image reported a failed check"
a=$(measure "${after}") || { echo "FAIL: the after image failed AC3 or AC5 (see above)"; failed=1; }
if ! [[ "${a}" =~ ^[0-9.]+$ && "${b}" =~ ^[0-9.]+$ ]]; then
  echo "FAIL: no measurement (before='${b}' after='${a}')"
  exit 1
fi
echo "before median: ${b} s"
echo "after  median: ${a} s"

# Each option alone on the after image, so the guide can say what it is worth. The AC3 check is
# skipped for these runs because RUN_ENV is set.
variant() {
  local name="$1" env="$2" v
  v=$(RUN_ENV="${env}" measure "${after}") || v="failed"
  echo "variant ${name}: ${v} s"
}
if [[ "${CPUS}" == "0.5" ]]; then
  variant no-cds-archive "-e JDK_JAVA_OPTIONS=-Xshare:off"
  variant lazy-init "-e SPRING_MAIN_LAZY_INITIALIZATION=true"
  # TieredStopAtLevel=1 is the image default now; level 4 keeps its cost visible.
  variant tiered-full "-e JDK_JAVA_OPTIONS=-XX:TieredStopAtLevel=4"
  variant serial-gc "-e JDK_JAVA_OPTIONS=-XX:+UseSerialGC"
  variant ci-compiler-count-2 "-e JDK_JAVA_OPTIONS=-XX:CICompilerCount=2"
  # JDK_JAVA_OPTIONS has no spaces inside the value, as RUN_ENV words cannot contain them.
  variant otel-agent "-e JDK_JAVA_OPTIONS=-javaagent:/otel/opentelemetry-javaagent.jar"
fi

awk -v b="${b}" -v a="${a}" -v t="${target}" 'BEGIN {
  gain = (b - a) / b * 100
  printf "gain: %.1f%% (target %d%%)\n", gain, t
  exit !(gain >= t)
}'
result=$?
((failed)) && exit 1
[[ "${CPUS}" == "0.5" ]] && exit "${result}"
exit 0
