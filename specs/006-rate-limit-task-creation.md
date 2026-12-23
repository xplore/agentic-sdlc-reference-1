# Spec 006: Rate-limit task creation per client

| | |
|---|---|
| Issue | #5 |
| Status | Draft |
| Author | Spec agent |

## Problem

TaskFlow's API is public. Anyone can call `POST /api/tasks` in a tight loop and fill the free database, which is shared with staging. Each client should be able to create only a limited number of tasks per minute, with normal use unaffected.

## Acceptance criteria

- **AC1**: Given a client that has made 30 successful or failed `POST /api/tasks` calls in the current minute, when it sends another, then the response is `429` with content type `application/problem+json`, `status` = 429, `title` = "Too Many Requests" and a fixed `detail`, and no task is created.
- **AC2**: Given the 429 response, then it has a `Retry-After` header with a whole number of seconds (at least 1) until the client's window ends.
- **AC3**: Given a client at its limit, when the window has passed (clock advanced), then its next create succeeds with `201`.
- **AC4**: Given a client at its limit, when it calls `GET /api/tasks`, `GET /api/tasks/{id}`, `PUT /api/tasks/{id}/status`, `PUT /api/tasks/{id}/due-date` or `DELETE /api/tasks/{id}`, then these are not limited.
- **AC5**: Given client A at its limit, when client B (another IP) creates a task, then B gets `201`.
- **AC6**: Given `TASKFLOW_CREATE_LIMIT_PER_MINUTE=N` (property `taskflow.rate-limit.create-per-minute`, default 30), then the limit is N. Not set means 30. A value below 1 fails startup.
- **AC7**: Given `taskflow.rate-limit.trust-proxy=false` (default), when a request has an `X-Forwarded-For` header, then the client key is the socket remote address and the header is ignored (so it can't be used to dodge the limit).
- **AC8**: Given `trust-proxy=true` and `X-Forwarded-For: 1.2.3.4, 10.0.0.1`, then the client key is `1.2.3.4` (first address only). If the header is missing or its first entry is blank or not an IP literal, the remote address is used.
- **AC9**: Given more distinct clients than `taskflow.rate-limit.max-clients` (default 10000), then the number of tracked clients never exceeds that value; expired entries are removed first, then the oldest entry.
- **AC10**: Given a request rejected with 400 by validation, then it still counts toward the limit (the filter runs before the controller).

## Design

- `application`: `CreateRateLimiter` (plain class, no web imports): `Decision tryAcquire(String clientKey)` returns allowed, or the retry-after duration. Fixed one-minute window per client, kept in a `ConcurrentHashMap`/synchronised map of `{windowStart, count}`. Uses the injected `Clock`. Enforces `maxClients` as in AC9 (sweep expired, then evict oldest by window start).
- `web`: `CreateRateLimitFilter` (`OncePerRequestFilter`) applies only to `POST /api/tasks`. It resolves the client key (AC7/AC8), calls the limiter, and on rejection writes a `ProblemDetail` JSON body with `Retry-After` through the same `ObjectMapper` (filters run outside `ApiExceptionHandler`). Properties in a `@ConfigurationProperties("taskflow.rate-limit")` record: `createPerMinute` (default 30, `@Min(1)`), `trustProxy` (default false), `maxClients` (default 10000).
- `application.yml`: bind `create-per-minute: ${TASKFLOW_CREATE_LIMIT_PER_MINUTE:30}` and `trust-proxy: ${TASKFLOW_TRUST_PROXY:false}`.
- No DB, migration, domain or UI change. Log rejections at INFO without the full header contents. The UI already shows API problem details generically, so no change there.
- Deployment: Render's environments need `TASKFLOW_TRUST_PROXY=true`. `render.yaml`/`infra/` are human-owned, so a maintainer must set it. Without it, every client shares the proxy's IP and one limit.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1, AC2, AC4, AC5, AC10 | `@WebMvcTest` with filter and a fixed limit | `CreateRateLimitFilterTest` |
| AC3, AC9 | unit, with a mutable test `Clock` | `CreateRateLimiterTest` |
| AC6 | unit, `ApplicationContextRunner` for defaults, override and invalid value | `RateLimitPropertiesTest` |
| AC7, AC8 | `@WebMvcTest` with `trust-proxy` true and false | `CreateRateLimitFilterTest` |
| AC1, AC4 end to end | `@SpringBootTest` Testcontainers: 429 after the limit, GET still 200 | `TaskRateLimitIntegrationTest` |

## Out of scope

- Authentication, per-user quotas, limits on other endpoints, Redis or any shared store.
- Changing `render.yaml` or `infra/`.
- IPv6 prefix grouping and `Forwarded` (RFC 7239) header support.

## Risks and open questions

- **Proxy trust**: a boolean flag (off by default) was chosen over detecting Render by header. A wrongly enabled flag lets clients spoof their IP. Reviewer to confirm that Render's proxy appends the real client IP so the first entry is trusted, and that the instance is not reachable directly.
- **Memory bound**: at the cap, eviction of the oldest entry can reset another client's count. An attacker with many IPs could use this. Accepted for a free-tier app; the alternative (reject new clients at the cap) risks locking out real users.
- **Fixed window** allows up to 2x the limit across a window boundary. Accepted for simplicity.
- State resets on restart or redeploy, and each environment has its own limit.
