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
- **`-XX:TieredStopAtLevel=1`** (adopted, maintainer decision) is in `JAVA_TOOL_OPTIONS`. The JIT then uses only the C1
  compiler. The app spends its life waking up on a fraction of a CPU, so quick start-up is worth more than peak throughput.
  **Someone on a paid plan with steady load should remove this flag**, because it limits peak throughput.
- **One image layer.** The app is now a single layer (`COPY --from=cds /app/`), so the dependency/application split is
  gone and each deploy pushes all of it, not only the changed application classes.
- **Unpinned Postgres in the training stage.** The `cds` stage runs `apk add postgresql su-exec` at build time, with no
  pinned version. It never reaches the final image, which only gets `/app`.
- **Not adopted:** lazy initialisation (gain of about 0.5 s, and it can hide startup failures), `-XX:+UseSerialGC` and
  `-XX:CICompilerCount=2` (no gain). Fewer auto-configurations is not needed, because the target is met.

## Method

`deploy/startup-check.sh <image>` starts the image with `--memory=512m --cpus=0.5` next to a fresh Postgres, polls
`/actuator/health/readiness` with `curl` only, and prints the median of `RUNS` (default 3) runs. It also checks that
the first `GET /api/tasks` answers 2xx in under 10 s (AC5) and that no OTel agent is attached (AC3).
`deploy/startup-compare.sh <before> <after>` prints both medians, then the after image with each candidate on its own.
At 0.5 CPU it exits non-zero when the gain is below 25%, and the variants run only there (the `tiered-full` variant,
`-XX:TieredStopAtLevel=4`, keeps the cost of the default flag visible). At any other `CPUS` it measures only before and
after, with `RUNS` defaulting to 1. The `startup-time.yml` workflow runs it at 0.5 and 0.1 CPU.
`deploy/test-startup-check.sh <image>` is the self-test. None of this runs in `./mvnw verify`.

## Measurements

**Final image, both changes together** (`Startup time` run on commit ecdebe2, 2026-12-26):

| CPU | Before (s) | After (s) | Gain |
|---|---|---|---|
| 0.1 (one run each), closest to Render's free tier | 176.3 | 47.0 | 73.3% |
| 0.5 (median of 3) | 22.9 | 6.5 | 71.6% |

That machine was faster than the first run's, so compare the gains between runs, not the seconds.

**On Render (AC7), v0.19.0, after 36 idle minutes:** the whole ops check took 61 s. It woke both environments in
parallel and then ran every health probe, so neither took longer than 61 s to wake, against 162 s and 180 s before.
One sample. From the next release the check prints each environment's time in its log.

**First run.** These numbers come from the first `Startup time` run (commit 6a9ccc4), at 0.5 CPU, median of 3 runs,
**before `-XX:TieredStopAtLevel=1` became the default**. The "After" column is the CDS image with one option added, as
that run measured it. The 0.1 CPU run was cancelled at its 45-minute limit (two images and six variants, three runs
each); the script now measures only before and after there. The self-test `test-startup-check.sh` passed every case.

| Option | Before (s) | After (s) | Decision and why |
|---|---|---|---|
| Baseline vs CDS archive, 0.5 CPU | 35.4 | 21.9 (38.1% less; target 25%) | Adopted. Target met |
| Archive off (`-Xshare:off`) on the after image | n/a | 33.4 | Shows the archive is worth about 11.5 s |
| Lazy initialisation | 21.9 | 21.4 | Rejected: about 0.5 s, and it can hide startup failures |
| Fewer auto-configurations | not measured | not measured | Not needed, the target is met |
| `-XX:TieredStopAtLevel=1` | 21.9 | 10.7 (69.8% less than 35.4) | Adopted: quick start-up matters more than peak throughput |
| `-XX:+UseSerialGC` | 21.9 | 22.7 | Rejected: no gain |
| `-XX:CICompilerCount=2` | 21.9 | 23.5 | Rejected: no gain |
| OTel agent (cost when turned on) | 21.9 | 59.6 | Stays off by default (AC3); adds about 38 s |

AC2 memory check on the same run: peak 316 MB of the 460 MB limit, 154580 of 154580 requests answered 2xx, 46 threads.
With `-XX:TieredStopAtLevel=1` (commit de50861) it passed again: peak 237 MB, 110360 of 110360 requests answered 2xx,
34 threads. The same load got about 29% fewer requests through, which is the price of the flag (one run each, on
shared CI machines, so treat it as a rough figure).
