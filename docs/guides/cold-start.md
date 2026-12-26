# Cold start on Render's free tier

Spec: `specs/022-cold-start.md` (#126). After about 30 minutes idle the first request took 162 s (staging) and 180 s
(production). Free instances have little CPU, so JVM startup dominates.

## What changed

- **AppCDS archive** (adopted for measurement, see AC4 below). `deploy/Dockerfile` has a build stage `cds` that
  runs the app once with `-XX:ArchiveClassesAtExit=/app/app.jsa -Dspring.context.exit=onRefresh` against a throwaway
  Postgres installed in that stage only. The archive is copied to the final image and used through
  `-XX:SharedArchiveFile=/app/app.jsa -Xshare:auto` in `JAVA_TOOL_OPTIONS`. JDK 21 has no AOT cache (JDK 24+).
- **Layout.** The image now runs the extracted jar (`java -jar /app/app.jar`, `-Djarmode=tools extract` without
  `--launcher`) because AppCDS needs a stable jar class path. Same JAR, same non-root user.
- **Safe fallback.** If the training run fails, the build still succeeds and the image has no archive.
  `-Xshare:auto` (never `:on`) then starts the app normally, only slower. A stale archive is also ignored.
- **OTel agent** stays off by default (AC3): the image sets no `JDK_JAVA_OPTIONS`, and `otlp_endpoint` is empty on
  staging and production, so it does not explain the 162 to 180 s.
- **Not adopted unmeasured:** lazy initialisation, fewer auto-configurations and JIT/GC flags. They are the last
  resort (see the spec) and are only added if the numbers below say the CDS archive alone misses the 25% target.

## Method

`deploy/startup-check.sh <image>` starts the image with `--memory=512m --cpus=0.5` next to a fresh Postgres, polls
`/actuator/health/readiness` with `curl` only, and prints the median of `RUNS` (default 3) runs. It also checks that
the first `GET /api/tasks` answers 2xx in under 10 s (AC5) and that no OTel agent is attached (AC3).
`deploy/startup-compare.sh <before> <after>` prints both medians, then the after image with each candidate on its own.
At 0.5 CPU it exits non-zero when the gain is below 25%. The `startup-time.yml` workflow runs it at 0.5 and 0.1 CPU.
`deploy/test-startup-check.sh <image>` is the self-test. None of this runs in `./mvnw verify`.

## Measurements

The implementer agent cannot run Docker. **The numbers below are still to be filled in** from the `Startup time`
workflow on the pull request (AC1, AC6) and from the staging report (AC7).

| Option | Before (s) | After (s) | Decision and why |
|---|---|---|---|
| Baseline vs CDS archive, 0.5 CPU | _pending_ | _pending_ | _pending_ |
| Baseline vs CDS archive, 0.1 CPU (one run each) | _pending_ | _pending_ | _pending_ |
| Lazy initialisation | _pending_ | _pending_ | _pending_ |
| Fewer auto-configurations | not measured | not measured | Only if the conditions report shows a gain |
| JIT/GC flags (`TieredStopAtLevel=1`, `UseSerialGC`, `CICompilerCount`) | _pending_ | _pending_ | _pending_ |
| OTel agent (cost when turned on) | _pending_ | _pending_ | Stays off by default (AC3) |

AC2 (`deploy/memory-check.sh` and `deploy/test-memory-check.sh`) must be run again on the final image.
