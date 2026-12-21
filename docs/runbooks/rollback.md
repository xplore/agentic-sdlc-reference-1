# Runbook: roll back

Rolling back is deploying the previous good version. Images are immutable and signed, so the
old one is exactly what ran before.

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
