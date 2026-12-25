# JVM memory sizing for the 512 MB container

Spec: `specs/021-jvm-memory-sizing.md` (#122). This sizing is worth having on its own. **It is not claimed to
fix or explain the 502s seen on 2026-12-25.** Their root cause is still open.

## Flags (`JAVA_TOOL_OPTIONS` in `deploy/Dockerfile`)

| Flag | Value | Why |
|---|---|---|
| `-Xmx` | 192m | Heap committed about 122 MB under load, with no OOM. 192 MB leaves room to grow. The old 75% setting (384 MB) did not fit with the non-heap areas. |
| `-XX:MaxMetaspaceSize` | 128m | Metaspace plus class space committed about 109 MB (22.5k classes). 128 MB leaves about 15% headroom. |
| `-XX:ReservedCodeCacheSize` | 48m | JIT code committed about 27 MB with this cap (the default cap reserved 253 MB and committed 54 MB). A full cache only slows JIT, it doesn't crash. |
| `-XX:MaxDirectMemorySize` | 32m | The app does no heavy NIO buffer work. This bounds an otherwise heap-sized default. |
| `-Xss` | 512k | Peak thread count was 35 (rounded to 40 in the sum), so stacks cost about 20 MB. |
| `-XX:+ExitOnOutOfMemoryError` | kept | An in-JVM OOM ends the process (exit 3) so the platform restarts it, not a half-dead JVM. |

Sum of the caps: 192 + 128 + 48 + 32 + 40 x 0.5 = **420 MB**. With 64 MB headroom that is 484 MB, below 512 MB
(AC1, checked by `deploy/test-memory-check.sh`; `measured_threads` there is 40).

## Method

1. `./mvnw -DskipTests package`, then `docker build -f deploy/Dockerfile -t taskflow:mem .`
2. `PRINT_NMT=1 deploy/memory-check.sh taskflow:mem` runs the image with `--memory=512m` next to Postgres 16 and
   applies 60 s of `curl` load from 20 workers (list, search, health, and about 20 creates per minute so the create
   rate limit is rarely hit). `PRINT_NMT=1` adds Native Memory Tracking and prints its summary at exit. The JRE
   image has no `jcmd`, so `-XX:+PrintNMTStatistics` is used instead.
3. The script reads the cgroup `memory.peak` (a true peak, includes page cache), `OOMKilled`, the restart count, the
   status codes and the peak thread count. It fails above 460 MB (90% of the limit).

Check it with `deploy/memory-check.sh <image>` and `deploy/test-memory-check.sh <image>`. Both need Docker (cgroup v2).

## Raw numbers (GitHub runner, 60 s, about 22,000 requests, 99.9% HTTP 200, the rest 201)

| Run | Heap committed | Metaspace + class space | Code committed | Peak threads | `memory.peak` | OOMKilled |
|---|---|---|---|---|---|---|
| Before (`MaxRAMPercentage=75`, 384 MB heap) | 122 MB | 109 MB | 54 MB | 24 at exit | 365 MB | false |
| After (flags above) | 122 MB | 109 MB | 27 MB | 35 | **347 MB** | false |
| After, with OTel agent, metaspace 192m | 174 MB | 114 MB + class space | n/a | 35 | 423 MB | false |

Ceiling: 460 MB. The measured value is 347 MB. The load on Render will differ from a CI runner.

## OTel agent

The default image runs without it. With `JDK_JAVA_OPTIONS=-javaagent:/otel/opentelemetry-javaagent.jar` the
**128m metaspace cap is too small**: the JVM died with `OutOfMemoryError: Metaspace`. With
`-XX:MaxMetaspaceSize=192m` added to the same `JDK_JAVA_OPTIONS` the run passed at 423 MB peak, which is close to the
460 MB ceiling. Plan about **+80 MB** and, on the free tier, expect little margin.

## Overriding

- `JDK_JAVA_OPTIONS` **adds** to the image flags (the later value wins, so `-Xmx256m` there overrides `-Xmx192m`).
  The image's other memory flags and `ExitOnOutOfMemoryError` stay.
- `JAVA_TOOL_OPTIONS` **replaces** them, because the image sets that same variable. Then you must repeat every memory
  flag you still want.

## CI

These checks need Docker and are not part of `./mvnw verify`. Proposed step for the maintainer (`.github/` is human-owned):
build the JAR and the image, then run `deploy/test-memory-check.sh <image>` and `deploy/memory-check.sh <image>`.
