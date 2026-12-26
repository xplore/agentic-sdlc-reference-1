# Spec 022: Shorten the cold start on Render's free tier

| | |
|---|---|
| Issue | #126 |
| Status | Draft |
| Author | Spec agent |

## Problem

After about 30 minutes idle, the first request took 162 s on staging and 180 s on production (measured on #119). That caused two false "health check hangs" (#20, #119) and a first-time visitor waits about 3 minutes. Free instances have little CPU, so JVM startup (class loading, Spring context, Flyway, JPA) dominates. #122 has landed: `deploy/Dockerfile` has explicit memory flags (`-Xmx176m` and others, budget 446 MB + 64 MB headroom). Any startup change must keep that budget and the 460 MB peak ceiling.

## Acceptance criteria

- **AC1**: Given the image built from `deploy/Dockerfile` and run with `--memory=512m --cpus=0.5` against a fresh Postgres, when the container starts, then time from `docker run` to the first 200 on `/actuator/health/readiness` is recorded as the median of at least 3 runs, before and after the change, in `docs/guides/`. The "after" median is at least 25% below "before". (CPU limit stands in for the free tier; absolute numbers differ on Render.)
- **AC2**: Given the chosen change, when `deploy/memory-check.sh` runs, then it still passes (no OOM kill, no restart, >= 90% 2xx, `memory.peak` <= 460 MB) and `deploy/test-memory-check.sh` still passes (AC1 sum and AC4/AC5 of spec 021).
- **AC3**: Given the image started with the default environment (no `JDK_JAVA_OPTIONS`), when its JVM flags and process arguments are inspected, then the OpenTelemetry agent is not attached.
- **AC4**: Given the image has a class-data-sharing archive (if the measurement picks that option), when the container starts, then the JVM log (`-Xshare:auto -Xlog:cds`) shows the archive was mapped, and when the archive is missing or unusable, then the app still starts (`-Xshare:auto`, never `-Xshare:on`).
- **AC5**: Given the change, when a user creates, lists, searches and edits tasks through the existing endpoints, then behaviour is unchanged: `./mvnw verify` and the Playwright journey pass without edits to existing tests, and the first request after readiness is answered in under 10 s in the check from AC1.
- **AC6**: Given the guide, then it records for each compared option (CDS archive, lazy initialisation, fewer auto-configurations, JIT/GC flags, OTel agent) the measured before/after, and why it was adopted or rejected.
- **AC7**: Given the change is deployed to staging after an idle period of at least 30 minutes, then the ops check's `staging-info` timing (from `tools/ops/collect.sh`) is reported in the PR next to the 162 s baseline. This is a report, not a gate.

## Design

- **Measure first.** A script `deploy/startup-check.sh <image>` starts the image (`--memory=512m --cpus=0.5`, Postgres as in `memory-check.sh`), polls readiness with `curl` only, prints seconds, and repeats N times (default 3). Used for the baseline and each candidate; asserts AC3 and AC5's first-request bound. Self-test in `deploy/test-startup-check.sh` (needs Docker).
- **Candidates, each measured alone then combined:**
  1. *Class-data sharing archive* built into the image. JDK 21 has no AOT cache (that is JDK 24+), so use AppCDS: a build-stage training run with `-XX:ArchiveClassesAtExit` (Spring Boot `-Dspring.context.exit=onRefresh`; needs a database in the build, so the implementer may use a throwaway Postgres service or a profile that skips the DB, and must say which), copied into the final image and used with `-XX:SharedArchiveFile` plus `-Xshare:auto`. A runtime `-XX:+AutoCreateSharedArchive` is not enough alone, because a free instance's filesystem is lost on sleep.
  2. *Lazy initialisation* (`SPRING_MAIN_LAZY_INITIALIZATION=true` in the image `ENV`). Cost: first requests are slower and wiring errors surface later; AC5 bounds that.
  3. *Fewer auto-configurations*: exclude those the app does not use, found from the conditions report. Only if the measurement shows a gain.
  4. *JVM flags*: `-XX:TieredStopAtLevel=1`, `-XX:+UseSerialGC`, `-XX:CICompilerCount`. Must keep the 021 budget (re-run its AC1 sum) and are kept only if throughput under the 021 load does not make AC2 fail.
- **OTel agent.** The image does not attach it by default (the `Dockerfile` comment and AC3). But `infra/modules/render/main.tf` sets `JDK_JAVA_OPTIONS=-javaagent:...` whenever `otlp_endpoint` is non-empty, so staging and production may be running it. The agent is a known large startup cost. Agents can't see the Render environment, so the implementer measures the agent's cost with `JDK_OPTS` and reports it; changing Terraform is a human decision (below).
- Files: `deploy/Dockerfile`, `deploy/startup-check.sh`, `deploy/test-startup-check.sh`, `docs/guides/` (extend `jvm-memory.md` or add `cold-start.md`), and `application.yml` only if an option needs it. No API, schema or UI change.
- **Enforcement**: like spec 021, Docker checks are not in `./mvnw verify`. The PR text proposes a CI step for a maintainer, because `.github/` is human-owned.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1 | shell measurement, median of N runs; numbers recorded in the guide | `deploy/startup-check.sh` |
| AC2 | existing shell checks | `deploy/memory-check.sh`, `deploy/test-memory-check.sh` |
| AC3 | shell test: inspect running JVM args | `deploy/test-startup-check.sh` |
| AC4 | shell test: archive mapped; missing archive still starts | `deploy/test-startup-check.sh` |
| AC5 | existing suite plus first-request bound | `./mvnw verify`, Playwright journey, `deploy/startup-check.sh` |
| AC6 | review of the doc (no automated test) | `docs/guides/` |
| AC7 | manual report in the PR, from the ops check | PR description |

## Out of scope

- Paid plans, and keep-alive pings that defeat the free tier's sleep.
- Render's own wake-up time before the container starts (not controllable).
- Root cause of the 502s (spec 021).
- Editing `infra/` or `.github/` (human-owned; proposed in the PR text).

## Risks and open questions

- **Decision for a human:** is the OTel agent currently enabled on staging and production (`otlp_endpoint` set)? If yes, the biggest single gain may be turning it off on the free tier, which is a Terraform change a maintainer must make.
- The 25% target in AC1 is a guess. If no option reaches it, the implementer reports the numbers on the issue and stops rather than weakening the AC.
- CI-runner timings with `--cpus=0.5` only approximate Render; AC7 is the real check, and it is noisy (one sample per environment).
- A build-time training run adds image build time and a DB dependency to the build; a stale archive after a dependency change is harmless (falls back) but slower. The archive must be built from the same JAR and JDK as the image.
- Lazy initialisation can move a startup failure to the first request; health checks might then pass on a broken app.
