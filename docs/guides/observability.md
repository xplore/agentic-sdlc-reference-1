# Observability

| Signal | Tool | On by default | Configured by |
|---|---|---|---|
| Errors | Sentry (Spring Boot starter) | Yes, once Sentry is provisioned | `SENTRY_DSN`, `SENTRY_ENVIRONMENT` (Terraform), `SENTRY_RELEASE` (image) |
| Health | Spring Boot Actuator `/actuator/health/{liveness,readiness}`; full `/actuator/health` (component names only) answers UP or DOWN within 10 s even if the database is unresponsive (Hikari `connection-timeout` 5 s; PostgreSQL `socketTimeout` 8 s bounds reads on a stalled connection) | Yes | Render health check, smoke tests |
| Version | `/actuator/info` (build info) | Yes | Maven `build-info` |
| Metrics | Actuator `/actuator/prometheus` | Yes | scrape it, or export with OpenTelemetry |
| Traces + metrics | OpenTelemetry Java agent, in the image | No (opt-in) | `otlp_endpoint`, `otlp_headers` (Terraform) |
| Logs | JSON (Elastic Common Schema) to stdout | Yes on Render | `LOGGING_STRUCTURED_FORMAT_CONSOLE=ecs` |
| Delivery and agent metrics | `agent-metrics.yml` weekly report | Yes | [metrics.md](metrics.md) |

## Sentry

The starter is inactive when `SENTRY_DSN` is empty (local runs, tests, CI). On Render,
Terraform injects the DSN of the project it created. Each error carries the environment
(`staging`/`production`) and the release (`taskflow@<version>`, baked into the image), so you
can tell which deploy introduced it. No personal data is sent (`send-default-pii: false`).

**Check it works:** handled errors (404, validation) are not sent, by design. To see an event,
send a test one with `SENTRY_DSN=<dsn> sentry-cli send-event -m "hello"` (the DSN is under
the project's *Settings, Client Keys*), then open *Issues*.

## OpenTelemetry (optional, Grafana Cloud free tier)

The image contains the OpenTelemetry Java agent (version and checksum pinned in
`deploy/Dockerfile`), but it only attaches when `JDK_JAVA_OPTIONS` names it, to keep the free
tier's 512 MB for the app. Setting `otlp_endpoint` in Terraform sets that, with
`-XX:MaxMetaspaceSize=192m` (the agent loads many extra classes, so it needs a higher metaspace
cap than the image's own), and the exporter variables for both services. Traces then show every HTTP request and SQL statement, tagged
with `service.name=taskflow`, `service.version` and `deployment.environment.name`.

## How the agents use it

- The **ops-investigator** runs daily. First a deterministic step (`tools/ops/collect.sh`)
  gathers health and version from both environments, recent deploy runs, and unresolved
  Sentry issues (with a read-only token that only that step sees). Per environment it calls
  `/actuator/info` first (240 s limit, so a cold start is not mistaken for a hang), then
  `/actuator/health` (90 s limit) and each health component alone (15 s limit), recording the seconds each
  took. The two environments are checked in parallel. The agent then reads those
  files and opens or updates an issue for each problem, mapped to the code, with reproduction
  steps. It has no network access and no secrets, and cannot restart, roll back or change anything.
- Run it on demand: *Actions, Agent - ops, Run workflow*, with a question such as
  "Why did the last production deploy fail?".
