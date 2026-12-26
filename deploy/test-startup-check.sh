#!/usr/bin/env bash
# shellcheck disable=SC2016  # check() evals single-quoted conditions on purpose
# Tests for the cold-start change (spec 022, #126): AC3 no OTel agent by default, AC4 the CDS archive
# is mapped and a missing archive still starts. Needs Docker. Usage: deploy/test-startup-check.sh <image>
# shellcheck disable=SC2034  # variables are read by check() through eval
set -uo pipefail

image="${1:?usage: test-startup-check.sh <image>}"
here="$(dirname "$0")"
failures=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; failures=$((failures + 1)); fi; }

# AC3: default environment has no agent: neither JDK_JAVA_OPTIONS nor the JVM's final arguments name one.
env_all=$(docker image inspect -f '{{range .Config.Env}}{{println .}}{{end}}' "${image}")
check "AC3: image sets no JDK_JAVA_OPTIONS" '! grep -q "^JDK_JAVA_OPTIONS=" <<<"${env_all}"'
check "AC3: no -javaagent in the image environment or entrypoint" \
  '! grep -q javaagent <<<"${env_all}$(docker image inspect -f "{{.Config.Entrypoint}}" "${image}")"'
flags=$(docker run --rm --entrypoint java "${image}" -XX:+PrintFlagsFinal -version 2>&1)
check "AC3: the JVM runs no agent by default" '! grep -q javaagent <<<"${flags}"'

# Maintainer decision: C1 only, for start-up on a fraction of a CPU (docs/guides/cold-start.md).
check "the image sets -XX:TieredStopAtLevel=1" \
  'grep -qE -- "^JAVA_TOOL_OPTIONS=(.* )?-XX:TieredStopAtLevel=1( |$)" <<<"${env_all}"'

# AC4: the archive is mapped (log shows it) ...
log=$(docker run --rm --entrypoint java "${image}" -Xshare:auto -Xlog:cds -XX:SharedArchiveFile=/app/app.jsa \
  -cp /app/app.jar -version 2>&1 || true)
check "AC4: the CDS archive exists in the image" 'docker run --rm --entrypoint test "${image}" -s /app/app.jsa'
# "Mapped static region" is the JDK's own archive; ours is the dynamic one. A truncated archive logs no
# dynamic region; one that does not match its jar logs the regions and then "unable to use".
check "AC4: the JVM log shows our archive was mapped" 'grep -qiE "mapped dynamic +region" <<<"${log}" && ! grep -qi "unable to use shared archive" <<<"${log}"'
check "AC4: the image uses -Xshare:auto, never :on" \
  'grep -q "Xshare:auto" <<<"${env_all}" && ! grep -q "Xshare:on" <<<"${env_all}"'

# ... and a missing or unusable archive does not stop the app from starting.
bad=$(docker run --rm --entrypoint java -e JAVA_TOOL_OPTIONS= "${image}" -Xshare:auto \
  -XX:SharedArchiveFile=/nonexistent/app.jsa -version 2>&1)
check "AC4: a missing archive still starts the JVM" '[[ "${bad}" == *"openjdk version"* ]]'

# AC4 end to end: the app still becomes ready with the archive path pointing nowhere. JDK_JAVA_OPTIONS
# comes after the image's JAVA_TOOL_OPTIONS, so its path wins and every other image flag stays.
out=$(RUNS=1 RUN_ENV="-e JDK_JAVA_OPTIONS=-XX:SharedArchiveFile=/nonexistent/app.jsa" \
  "${here}/startup-check.sh" "${image}" 2>&1)
check "AC4: the app is ready with a missing archive" 'grep -q "^median=" <<<"${out}" && ! grep -q "^FAIL" <<<"${out}"'

# The script itself: it reports a median for a normal run.
out=$(RUNS=1 "${here}/startup-check.sh" "${image}" 2>&1)
check "startup-check reports a median and passes AC3 and AC5" 'grep -q "^median=" <<<"${out}" && ! grep -q "^FAIL" <<<"${out}"'

if ((failures > 0)); then
  echo "${failures} case(s) failed"
  exit 1
fi
echo "all startup cases passed"
