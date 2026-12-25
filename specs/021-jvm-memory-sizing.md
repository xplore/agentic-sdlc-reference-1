# Spec 021: Size the JVM for the 512 MB container, from measurements

| | |
|---|---|
| Issue | #122 |
| Status | Draft |
| Author | Spec agent |

## Problem

The image runs on Render's 512 MB free tier. `deploy/Dockerfile` sets only `-XX:MaxRAMPercentage=75 -XX:+ExitOnOutOfMemoryError`. 75% of 512 MB is 384 MB of heap. Metaspace, thread stacks, code cache and direct buffers sit on top of that, so total process memory may exceed the container limit and get the process OOM-killed. The 502s seen on 2026-12-25 (15:57Z production; 17:54Z both environments) are unexplained, and an OOM kill is only one candidate. **This spec does not claim that JVM sizing fixes or caused them.** Sizing the JVM below the limit is worth doing either way. Values must come from measurement, not guesses.

## Acceptance criteria

- **AC1**: Given the image built from `deploy/Dockerfile`, when it runs with `--memory=512m` and the default env, then the JVM's heap and non-heap limits are set explicitly (heap cap, metaspace cap, thread stack size) and the sum of the explicit caps (heap, metaspace, code cache, direct memory, and thread stacks at the measured thread count, which the guide records, see AC6) plus a headroom of at least 64 MB is at most 512 MB.
- **AC2**: Given the image running with `--memory=512m`, when a short load (default 60 s, at least 20 concurrent requests across list, create, search and health endpoints) runs, then the container is not OOM-killed (`State.OOMKilled=false`), has not restarted, and every request gets a non-5xx answer. A deliberate rate-limit answer (429) counts as non-5xx, but the load must still be meaningful: at least 90% of the requests must get a 2xx answer.
- **AC3**: Given that same run, when the container's peak memory is read from its cgroup (`memory.peak`, not a single reading at the end, which can miss the peak), then it is at most 460 MB (about 90% of the limit). The measured value and the 460 MB ceiling are recorded in `docs/guides/`.
- **AC4**: Given `-XX:+ExitOnOutOfMemoryError` is kept, when the JVM throws an `OutOfMemoryError` (forced with a deliberately tiny `-Xmx` in `JDK_JAVA_OPTIONS`, which keeps the image's own flags, so the test exercises the shipped `ExitOnOutOfMemoryError`), then the process exits non-zero.
- **AC5**: Given an operator sets `JAVA_TOOL_OPTIONS` or `JDK_JAVA_OPTIONS` in the environment (for example the OTel `-javaagent` setting in `docs/guides/observability.md`), then the image still starts and the override applies. `JDK_JAVA_OPTIONS` adds to the image's memory flags, so they are kept. `JAVA_TOOL_OPTIONS` replaces them, because the image sets that same variable; the guide says so. Each variable is tested separately.
- **AC6**: Given the chosen flags, then `docs/guides/` records the measurement method, the raw numbers (heap, metaspace, RSS, threads), and why each flag has its value.

## Design

- **Measure first** (implementation step 1, results go in the PR and the guide): build the image, run with `--memory=512m` against Postgres (`deploy/docker-compose.yml` style), apply the load, and record `docker stats`, `jcmd <pid> VM.native_memory summary` (via `-XX:NativeMemoryTracking=summary` for the measurement run only), and `OOMKilled`. Repeat with and without the OTel agent attached.
- **Dockerfile** (`deploy/Dockerfile`, only the `JAVA_TOOL_OPTIONS` line): replace the percentage with explicit values chosen from the numbers, e.g. `-Xmx`, `-XX:MaxMetaspaceSize`, `-XX:ReservedCodeCacheSize`, `-Xss`, `-XX:MaxDirectMemorySize`. Keep `-XX:+ExitOnOutOfMemoryError`. The flags above are candidates; the measurement decides which are needed and their values.
- **Check**: a script `deploy/memory-check.sh <image>` that runs the image with `--memory=512m`, applies the load with `curl` only (no new tools), and asserts AC2 and AC3 (peak from the cgroup `memory.peak`). Self-test in `deploy/test-memory-check.sh`, as `test-preflight.sh` does for preflight. Needs Docker.
- **Enforcement**: the checks need Docker and are not part of `./mvnw verify`. They run in a CI step that the maintainer adds in a follow-up PR, because `.github/` is human-owned. The implementation PR text proposes that step (build the image, run `deploy/memory-check.sh`). #122 stays open until that step is on `main`.
- No Java, API, schema or UI change.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1 | shell test: inspect the running JVM flags (`jcmd VM.flags`) and sum the caps | `deploy/test-memory-check.sh` |
| AC2 | shell load check with `--memory=512m` | `deploy/memory-check.sh` |
| AC3 | shell check of cgroup `memory.peak` against 460 MB | `deploy/memory-check.sh` |
| AC4 | shell test: run with a tiny `-Xmx` in `JDK_JAVA_OPTIONS`, assert non-zero exit | `deploy/test-memory-check.sh` |
| AC5 | shell test: run once with a `JAVA_TOOL_OPTIONS` override and once with a `JDK_JAVA_OPTIONS` override, assert each applies, and that the image's memory flags are kept with `JDK_JAVA_OPTIONS` | `deploy/test-memory-check.sh` |
| AC6 | review of the doc (no automated test) | `docs/guides/` |

## Out of scope

- Finding the root cause of the 502s (needs Render events and logs for 15:50 to 18:10Z, which agents can't reach).
- Startup time (own issue).
- Changing the Render plan or instance size, or anything under `infra/`.
- Adding the CI step itself (`.github/` is human-owned).

## Risks and open questions

- AC6 has no automated test. Reviewers should check the numbers.
- Load on a CI runner differs from Render. The 460 MB ceiling is fixed by decision, so if the measured peak is close to it, raise it on the issue.
- A tight heap cap may turn a rare OOM kill into an in-JVM `OutOfMemoryError` and restart under `ExitOnOutOfMemoryError`. That is better, but it is still a restart. If the measurement shows 512 MB is not enough with the app's current footprint, stop and raise it on the issue, because the fix is then a plan change.
- The OTel agent adds memory. The default image runs without it. The guide should state the extra headroom needed when it is attached.
