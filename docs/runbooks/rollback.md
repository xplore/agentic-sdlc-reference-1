# Runbook: roll back

Rolling back is deploying the previous good version. Images are immutable and signed, so the
old one is exactly what ran before.

## Automatic (production smoke test failed)

`deploy.yml` rolls back by itself, in the same run, when the **smoke test** of a production deploy
fails. An earlier failure needs no rollback: until Render switches over, the old version keeps serving.

- **Target:** the newest production version, other than the failed one, that ever passed its smoke test.
- **Result:** the run stays red and an issue labelled `incident` and `needs-human` opens. **Read its
  "Rollback result" first:** `succeeded`, `FAILED` or `NOT DONE`. The last two need you now: roll
  back by hand, as below.
- **One try per attempt.** A failed rollback never starts another.
- **If the gatekeeper app started the deploy**, the issue also gets `autonomy-paused`. That opens the
  circuit breaker: every gate is `human` until a person closes the issue.

### Rehearse it (staging)

1. *Actions, Rollback drill, Run workflow*, with the version now on staging.
2. Staging goes back to the last good production version. The drill opens an issue and closes it.
3. Put staging back: *Actions, Deploy*, environment `staging`, with the version you started from.

A drill can't reach production.

## By hand

1. Find the last good version: *Deployments, production* (or *Releases*).
2. *Actions, Deploy, Run workflow*: environment `production`, version = that tag.
   It already passed staging, so the staging-first gate passes.
3. Confirm with `<PRODUCTION_URL>/actuator/info` and the smoke test in the run.
4. Open (or update) the incident issue, and create a `fix:` issue for the bad release.

## Database migrations

Flyway migrations only move forward. Rollback is safe only when the bad release's migrations
are backward compatible (the old code works on the new schema). That is why specs must call
out migrations and reviewers check them: prefer *expand, then contract* over two releases
(add the new column first; remove the old one a release later). If a migration is not
backward compatible, fix forward with a new release instead of rolling back.
