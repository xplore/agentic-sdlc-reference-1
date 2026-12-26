# JVM memory sizing for the 512 MB container

Spec: `specs/021-jvm-memory-sizing.md` (#122). This sizing is worth having on its own. **It is not claimed to
fix or explain the 502s seen on 2026-12-25.** Their root cause is still open.

## Flags (`JAVA_TOOL_OPTIONS` in `deploy/Dockerfile`)

| Flag | Value | Why |
|---|---|---|
| `-Xmx` | 176m | Heap committed about 122 MB under load, with no OOM. 176 MB leaves room to grow. The old 75% setting (384 MB) did not fit with the non-heap areas. |
| `-XX:MaxMetaspaceSize` | 160m | Metaspace committed about 94 MB (plus about 18 MB for the class space, which is capped separately by `CompressedClassSpaceSize`). With `ExitOnOutOfMemoryError`, crossing the cap kills the app, so the cap has about 40% headroom over the measured value. |
| `-XX:ReservedCodeCacheSize` | 48m | JIT code committed about 31 MB with this cap (the default cap reserved 253 MB and committed 54 MB). A full cache only slows JIT, it doesn't crash. |
| `-XX:MaxDirectMemorySize` | 32m | The app does no heavy NIO buffer work. This bounds an otherwise heap-sized default. |
| `-Xss` | 512k | Peak thread count was 46 in the CI job. The sum allows for 60, so stacks can cost 30 MB. |
| `-XX:+ExitOnOutOfMemoryError` | kept | An in-JVM OOM ends the process (exit 3) so the platform restarts it, not a half-dead JVM. |

The same variable also carries flags that are not memory caps and are not part of this sum: `-XX:TieredStopAtLevel=1`,
`-XX:SharedArchiveFile=/app/app.jsa` and `-Xshare:auto` (spec 022, see `cold-start.md`). The memory flags above are unchanged.

Sum of the caps: 176 + 160 + 48 + 32 + 60 x 0.5 = **446 MB**. With 64 MB headroom that is 510 MB, below 512 MB
(AC1, checked by `deploy/test-memory-check.sh`; `budgeted_threads` there is 60). `deploy/memory-check.sh` also fails
if the peak thread count is unreadable or above 60.

## Method

1. `./mvnw -DskipTests package`, then `docker build -f deploy/Dockerfile -t taskflow:mem .`
2. `PRINT_NMT=1 deploy/memory-check.sh taskflow:mem` runs the image with `--memory=512m` next to Postgres 16 and
   applies 60 s of `curl` load from 20 workers (`deploy/memory-load.sh`: list, search, health, and about 20 creates per
   minute so the create rate limit is rarely hit). `PRINT_NMT=1` adds Native Memory Tracking and prints its summary at
   exit. The JRE image has no `jcmd`, so `-XX:+PrintNMTStatistics` is used instead.
3. The script reads the cgroup `memory.peak` (a true peak, includes page cache), `OOMKilled`, the restart count, the
   status codes and the peak thread count. It fails above 460 MB (90% of the limit).

Check it with `deploy/memory-check.sh <image>` and `deploy/test-memory-check.sh <image>`. Both need Docker (cgroup v2).
Variants: `APP_ENV` adds `docker run` words (for example `-e SENTRY_DSN=...`), `JDK_OPTS` adds to `JDK_JAVA_OPTIONS`.

The load reuses connections, which makes it about five times heavier than in the table below (measured earlier, with one
connection per request). The first CI run with it answered all 118,100 requests, peaked at **346 MB** and used 46 threads.

## Raw numbers (GitHub runner, 60 s, about 21,000 to 22,000 requests per run, 99.9% HTTP 200, the rest 201)

Values are NMT "committed" at exit, except the peaks, which come from `memory.peak`.

| Run | Heap | Metaspace | Class space | Code | Peak threads | `memory.peak` | OOMKilled |
|---|---|---|---|---|---|---|---|
| Before (`MaxRAMPercentage=75`, 384 MB heap) | 116 MB | 90 MB | 17 MB | 52 MB | 34 | 361 MB | false |
| After (flags above) | 117 MB | 90 MB | 17 MB | 30 MB | 35 | **345 MB** | false |
| After, `SENTRY_DSN` set (dummy, unreachable host) | 116 MB | 91 MB | 17 MB | 30 MB | 35 | 349 MB | false |
| After, OTel agent, `MaxMetaspaceSize=192m` | 169 MB | 113 MB | 21 MB | 33 MB | 50 | 429 to 436 MB | false |

Heap and metaspace are the same before and after on purpose: the change caps the areas, it does not shrink what the
app uses. The saving is in the code cache and in the heap ceiling. Exact NMT lines are in PR #132.

Ceiling: 460 MB. The load on Render will differ from a CI runner. The Sentry run used
`SENTRY_DSN=https://examplekey@o0.ingest.sentry.invalid/1` and passed all checks. The SDK did not add measurable
metaspace.

## OTel agent

The default image runs without it. With `JDK_JAVA_OPTIONS=-javaagent:/otel/opentelemetry-javaagent.jar` the
**160m metaspace cap is not enough to rely on** (the earlier 128m cap died with `OutOfMemoryError: Metaspace`).
Terraform (`infra/modules/render/main.tf`) therefore sets `-XX:MaxMetaspaceSize=192m` next to `-javaagent`; if you
enable the agent some other way, add it yourself. With that flag the run passed at 429 to 436 MB peak, close to the
460 MB ceiling, and with about 50 threads. That was with the lighter load, so expect more now and set `MAX_THREADS` if needed. Plan about **+85 MB**
and, on the free tier, expect little margin. See also [observability.md](observability.md).

## Overriding

- `JDK_JAVA_OPTIONS` **adds** to the image flags (the later value wins, so `-Xmx256m` there overrides `-Xmx176m`).
  The image's other memory flags and `ExitOnOutOfMemoryError` stay.
- `JAVA_TOOL_OPTIONS` **replaces** them, because the image sets that same variable. Then you must repeat every memory
  flag you still want.

## CI

The `Container memory (512 MB)` job in `ci.yml` builds the image and runs both scripts on every pull request. They need
Docker, so they are not part of `./mvnw verify`.
