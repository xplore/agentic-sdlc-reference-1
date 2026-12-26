# Spec 023: Gate modes 5/5: production deploy gate in agent mode, rollback and circuit breaker

| | |
|---|---|
| Issue | #78 (fifth of five; depends on #74 / spec 015, #75 / spec 016 and #77 / spec 020; tracking #79) |
| Status | Approved |
| Author | Spec agent |

## Problem

[ADR 0009](../docs/adr/0009-unattended-production-deploys.md) removed the production reviewer step in every mode, so `deploy.yml` now protects production only by checking who started the run. Handing Gate 3 to the gatekeeper app needs three things before any run can be unattended: the actor check must accept the gatekeeper only when the deploy gate's mode is exactly `agent`; a failed production smoke test must roll back to a version known to be good; and a circuit breaker must drop every gate back to `human` after trouble. This spec supersedes the earlier idea that reviewers are removed only in agent mode. The mode stays `human` after this lands.

## Acceptance criteria

"Deploy mode" is `tools/gates/effective-mode.sh deploy` (AC3), so an open or unreadable breaker also stops the gatekeeper in AC1. "Breaker open" means an open issue labelled `autonomy-paused` exists.

- **AC1**: Given the actor is the gatekeeper login and the deploy mode is exactly `agent`, when the production actor check runs, then it passes. Given the same actor and mode `human`, `shadow`, unset or invalid, then it fails. A `PROD_APPROVERS` member passes in every mode. Any other actor fails. An empty gatekeeper login never matches.
- **AC2**: Given no open `autonomy-paused` issue, when the breaker is read, then it reports `closed`. Given one or more, then `open`.
- **AC3**: Given the breaker state cannot be read (API error, malformed JSON, a full page of results that may be truncated, empty repo name), when the effective deploy mode is computed, then it is `human` and the reason is logged. The same holds for every gate: an open or unreadable breaker makes the effective mode `human` whatever the flag says. An invalid flag value also gives `human`.
- **AC4**: Given a production deploy of version V fails its smoke test (not any earlier step: until Render switches over, the old version keeps serving), when the rollback job runs, then it picks the newest production deployment whose version is not V and whose status history contains `success`, and redeploys that version. A later `inactive` doesn't count against it, because GitHub sets that on every older deployment. The version is the deployment's description and must match `vX.Y.Z` exactly; any other deployment is ignored, including those GitHub creates for the job's `environment:`. "Last good" is never just the previous tag.
- **AC5**: Given no such version exists, when the rollback job runs, then it redeploys nothing and only opens the incident issue.
- **AC6**: Given a rollback was already tried for this run and attempt (an issue with marker `<!-- rollback-for: <run id>/<attempt> -->` exists, open or closed), when the rollback job runs, then it does nothing. If the issues cannot be read, it still rolls back, because a broken production matters more than a duplicate issue. A person re-running the failed deploy is a new attempt and gets its own rollback. A failed rollback never triggers another one.
- **AC7**: Given a production deploy whose smoke test failed, whether the rollback worked, failed or had no target, then exactly one incident issue is opened for that attempt with labels `incident` and `needs-human`, the marker from AC6, the failed version, the target version (or "none"), the rollback result and the run link.
- **AC8**: Given the failed release added Flyway files under `app/src/main/resources/db/migration/` that the target version lacks, when the incident issue is written, then it lists them and says the database was not reverted and a person must check compatibility. The rollback is still tried, and its own smoke test decides whether it worked.
- **AC9**: Given the failed deploy was started by the gatekeeper, when the incident issue is opened, then it also carries `autonomy-paused`, which opens the breaker until a person closes it. For any other actor the label is not added. An empty gatekeeper login never matches.
- **AC10**: Given a person starts the production deploy, in any mode, then it behaves as before, except that a failed smoke test now rolls back and opens an incident. `./mvnw verify` is unchanged.

## Design

No Java, DTO, Flyway or UI change. Scripts are plain bash that read the GitHub API through `gh`, same style as the existing gate scripts and tests.

- **Agent may write** (`tools/gates/`, then `docs/`):
  - `check-deploy-actor.sh`: env `ACTOR`, `PROD_APPROVERS`, `GATEKEEPER_LOGIN`, `GATE_MODE*`; exit 0 or 1 (AC1).
  - `circuit-breaker.sh`: prints `open` or `closed`; exits non-zero when unreadable (AC2). `effective-mode.sh <gate>`: calls `resolve-mode.sh` and the breaker, prints `human` on any failure (AC3).
  - `pick-rollback-target.sh <failed-version>`: reads production deployments and their statuses, prints the version from the deployment description, or nothing (AC4, AC5). If the API cannot be read it exits non-zero, and the job treats that as no target.
  - `rollback-guard.sh <run-id> <attempt>` (AC6) and `render-incident.sh` (takes the actor and `GATEKEEPER_LOGIN` as inputs; builds the issue body and the label list, including the migration list from `git diff --name-status` between the two tags, AC7 to AC9).
  - Tests: one `test-*.sh` per script with a stubbed `gh` and canned JSON.
- **Maintainer implements** (human-owned; lands after the scripts):
  1. `.github/workflows/deploy.yml`:
     - replace the inline approver loop, and the same check in `deploy/preflight.sh`, with `check-deploy-actor.sh`;
     - give the smoke step an `id` and expose its outcome as a job output (`smoke`), because `needs.deploy.result` cannot say which step failed;
     - add a `rollback` job that calls `rollback.yml`, whose steps the staging drill shares: `needs: deploy`, `if: always() && inputs.environment == 'production' && needs.deploy.outputs.smoke == 'failure'`. It runs the guard and the picker, resolves the target's digest, verifies its signature, runs `deploy/render-deploy.sh` and `deploy/smoke-test.sh`, records the deployment, and opens the incident issue in a step that always runs.
     - The rollback runs **in the same workflow run**. It must not call `deploy.yml` again: GitHub doesn't allow a reusable workflow to loop, a second run would wait on the `deploy-production` concurrency group, and one started with the workflow token would fail the actor check. The run was already authorised, and the target already passed production. Being one job, it can't start another rollback.
     - Permissions: `contents: read`, `packages: read`, `issues: write`, `deployments: write`.
  2. Every gate workflow computes its mode through `effective-mode.sh`, with `issues: read` to see the breaker.
  3. Repository labels `incident` and `autonomy-paused` (Terraform).
  4. The gatekeeper login is a repository variable, `GATEKEEPER_LOGIN` (Terraform). Spec 020 reads it from the token step, but that would hand the app's private key to the deploy job. `gatekeeper-check.yml` fails if the variable doesn't match the app.
- **Order**: three PRs. (1) Agent: AC1 to AC3, the actor check, breaker and effective mode. (2) Agent, after (1) merges: AC4 to AC9, the rollback scripts. (3) Maintainer: workflow and label changes. The dispatch of production by the gatekeeper after staging, and its decision logic, are not in this spec.

## Test plan

Agents have no Docker, no secrets and no deploy access, so every automated test uses a stubbed `gh`. CI's "Guardrail hook tests" job runs every `tools/gates/test-*.sh`, so a new test needs no workflow change. The implementer can't run shell scripts or set the executable bit: it opens the PR without having run the tests, says so, and CI runs them. Tests and callers use `bash <path>`, so the bit isn't needed.

| AC | Test type | Where |
|---|---|---|
| AC1 | Bash table test (actor × mode × approvers, empty login) | `tools/gates/test-check-deploy-actor.sh` |
| AC2, AC3 | Bash test with canned JSON: none, one, many, API error, bad JSON, full page, invalid flag | `tools/gates/test-circuit-breaker.sh`, `tools/gates/test-effective-mode.sh` |
| AC4, AC5 | Bash fixtures: several deployments, failed version excluded, success then `inactive`, only failures, no or malformed description, API error, none | `tools/gates/test-pick-rollback-target.sh` |
| AC6 | Bash test: marker present for this attempt, for an earlier attempt, absent, issues unreadable | `tools/gates/test-rollback-guard.sh` |
| AC7 to AC9 | Bash golden-output test of the issue body and labels, with and without migrations, gatekeeper, other actor and empty login | `tools/gates/test-render-incident.sh` |
| AC10 | CI green; workflow diff review | maintainer PR checklist |

**Not proven yet** (nothing here can run without a live failure): the real `deploy.yml` wiring, a rollback against Render, and issue creation. The rollback job is production-only, so the maintainer proves its steps by running `rollback.yml` by hand, which can only reach staging, and records the run on #78. Production is never failed on purpose.

## Out of scope

- The gatekeeper dispatching the production deploy and its decision rules, the 2-a-day deploy cap, and Sentry checks (the next spec for #78, which stays open until then; meanwhile nothing starts a deploy as the gatekeeper).
- Other breaker triggers (red `main` after an autonomous merge, two reverts in 7 days); only a rollback of a gatekeeper-started deploy opens it here. They belong to the next spec too.
- Reverting database migrations; Terraform changes to the production environment.
- Setting any gate to `agent`, and docs or ADR updates beyond a note in `docs/guides/governance.md`.

## Risks and open questions

- Decided (Gate 1): rollback also runs for person-started deploys. ADR 0009 removed the approval, so nobody may be watching when a deploy fails.
- A smoke test that fails for a passing reason (a slow wake-up, a platform error) also rolls back. That is the safe side; the smoke test already retries for 5 minutes.
- Old code against a newer schema may fail. Additive migrations should work, but this is not guaranteed; the post-rollback smoke test and the incident issue are the only safety net.
- "Last good" relies on deployment statuses; a version deployed before statuses were recorded is never a target.
- The breaker is an issue label, so anyone with triage rights can close it. Closing it is the intended human reset.
