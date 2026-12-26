# Runbook: incident

An incident is anything that hurts users or breaks a control: production down or wrong, a
security finding in production, a failed signature check, or a `guard-main` alert.

## 1. Stabilise (minutes)

- **Bad release:** production rolls back by itself if its smoke test fails. Check the `incident`
  issue for the result, or roll back by hand ([rollback.md](rollback.md)).
- **Agent misbehaving:** turn agents off ([agents-kill-switch.md](agents-kill-switch.md)).
- **Leaked token:** revoke it at the provider now, then rotate ([rotate-tokens.md](rotate-tokens.md)).

## 2. Record

Open an issue titled `Incident: <what users see>` with label `needs-human` (guard-main does
this automatically for direct pushes). Note the start time, impact, and each action with
its time. Keep updates in that issue.

## 3. Investigate

- Sentry (environment, release), Render logs, the deploy run, `/actuator/health`.
- *Actions, Agent - ops, Run workflow* with a question gives a read-only summary. Agents
  never act on production.
- For `guard-main` alerts: who pushed, what changed (the compare link), and was it intended?
  Revert through a PR if not.

## 4. Close

When users are no longer affected, close with a short review in the issue: what happened,
why our gates did not catch it, and the follow-up issues (a test, a gate, a spec template,
an agent instruction). Blameless: fix the system, not the person.
