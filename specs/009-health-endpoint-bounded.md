# Spec 009: `/actuator/health` always answers in bounded time

| | |
|---|---|
| Issue | #20 |
| Status | Draft |
| Author | Spec agent |

## Problem

On staging and production `GET /actuator/health` hangs for 90 s or more with an empty body, while `/actuator/info` and `/actuator/health/readiness` answer. Deploys stay green because the smoke test and Render both use the readiness probe only. Monitoring and humans that call the full health endpoint get no answer. It should return UP when healthy and DOWN, not hang, when a dependency is slow. Render logs aren't reachable, so the culprit is unconfirmed. The code has no custom `HealthIndicator`, so the hang is in a Boot auto-configured contributor of the full composite (`db`, `diskSpace`, `ping`, `ssl`, liveness/readiness state), or in a Sentry/OTel interaction.

## Acceptance criteria

- **AC1**: Given the app and database are healthy, when `GET /actuator/health` is called, then it answers 200 `{"status":"UP"}` within 5 s.
- **AC2**: Given the same setup, when `GET /actuator/health` is called, then the composite includes the components `db`, `diskSpace`, `livenessState` and `readinessState`, all UP (`management.endpoint.health.show-components=always`, so names are visible but details stay hidden).
- **AC3**: Given the database does not respond (its container is paused), when `GET /actuator/health` is called, then it answers 503 `{"status":"DOWN"}` within 10 s and does not hang.
- **AC4**: Given the database is paused, when `GET /actuator/health/readiness` and `/actuator/health/liveness` are called, then they answer as today (the probe groups are unchanged, Render's check is not affected).
- **AC5**: Given a deployed environment, when `deploy/smoke-test.sh` runs, then it also calls `/actuator/health` with `--max-time 10` and fails if the status is not UP. (Proposal only, see Design.)

## Design

- **Step 1, reproduce first.** Write the AC1 to AC3 tests before any fix. If AC1 already fails locally, the failing contributor is the cause. Report which one in the PR. If AC1 passes locally, the cause is environmental (pool exhaustion, shared Postgres, network). Then AC3 is the fix target, because a bounded answer is the requirement either way.
- **Fix (config only, `app/src/main/resources/application.yml`)**, keeping each part only if the tests need it:
  - `spring.datasource.hikari.connection-timeout: 3000` and `validation-timeout: 2000`, so a dead DB or an exhausted pool fails the `db` check within seconds instead of the default 30 s. Check the effect on normal request handling in the PR (a request that waits more than 3 s for a connection fails fast).
  - `management.endpoint.health.show-components: always`, details still hidden.
  - If a specific contributor is the hang, disable it (`management.health.<name>.enabled=false`) only when it is not useful here, and name it in the PR.
- No new Java classes are expected. If config can't bound the check, the fallback is a small `HealthContributor` wrapper in `web` or `application` that runs the DB check with a timeout. Raise that in the issue before building it.
- No endpoint hiding, no change to exposure, no migration, no API/DTO change.
- **AC5, human-owned**: `deploy/smoke-test.sh` is maintainer-owned. The implementer adds this as a comment on the issue, and a maintainer applies it after AC1 passes:
  `curl -fsS --max-time 10 "${base_url}/actuator/health" | jq -e '.status == "UP"' >/dev/null || fail "/actuator/health not UP"`
- Docs: `docs/guides/observability.md` health row lists the full endpoint and its time bound.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1, AC2 | Testcontainers (`@SpringBootTest` + MockMvc, `assertTimeoutPreemptively` 5 s) | `HealthEndpointIntegrationTest#healthIsUpWithExpectedComponentsWithinTimeLimit` |
| AC3 | Testcontainers (pause the container with the Docker client, assert 503 within 10 s, unpause in `finally`) | `HealthEndpointIntegrationTest#healthIsDownNotHangingWhenDatabaseIsUnresponsive` |
| AC4 | Testcontainers, same class | `HealthEndpointIntegrationTest#probeGroupsAreUnaffectedByDatabaseOutage` |
| AC5 | manual, maintainer | smoke test run against staging after the fix deploys |

## Out of scope

- Changes to `infra/`, `.github/`, Render settings or the health check path.
- Adding health details, new indicators, or alerting.
- Investigating Render logs or the shared free-tier Postgres.

## Risks and open questions

- The hang may not reproduce in Testcontainers. Then the tests guard the bound (AC3) but don't prove the root cause. A reviewer should accept that, or ask for a staging experiment.
- Short Hikari timeouts can turn brief DB stalls into request errors. A reviewer should confirm 3 s is acceptable on the free tier, where the DB can be slow after wake-up.
- `show-components=always` exposes component names publicly (no details). A reviewer should confirm that is acceptable.
- Pausing a container depends on Docker CLI/API access in CI. If unavailable, AC3 falls back to pointing the datasource at a closed port.
