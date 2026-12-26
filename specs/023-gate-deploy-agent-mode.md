# Spec 023: Gate modes 5/5: production deploy gate in agent mode, rollback and circuit breaker

| | |
|---|---|
| Issue | #78 (fifth of five; depends on #74 / spec 015, #75 / spec 016 and #77 / spec 020; tracking #79) |
| Status | Draft |
| Author | Spec agent |

## Problem

[ADR 0009](../docs/adr/0009-unattended-production-deploys.md) removed the production reviewer step in every mode, so `deploy.yml` now protects production only by checking who started the run. Handing Gate 3 to the gatekeeper app needs three things before any run can be unattended: the actor check must accept the gatekeeper only when the deploy gate's mode is exactly `agent`; a failed production smoke test must roll back to a version known to be good; and a circuit breaker must drop every gate back to `human` after trouble. This spec supersedes the earlier idea that reviewers are removed only in agent mode. The mode stays `human` after this lands.

## Acceptance criteria

"Deploy mode" is `tools/gates/resolve-mode.sh deploy`. "Breaker open" means an open issue labelled `autonomy-paused` exists.

- **AC1**: Given the actor is the gatekeeper login and the deploy mode is exactly `agent`, when the production actor check runs, then it passes. Given the same actor and mode `human`, `shadow`, unset or invalid, then it fails. A `PROD_APPROVERS` member passes in every mode. Any other actor fails. An empty gatekeeper login never matches.
- **AC2**: Given no open `autonomy-paused` issue, when the breaker is read, then it reports `closed`. Given one or more, then `open`.
- **AC3**: Given the breaker state cannot be read (API error, malformed JSON, a full page of results that may be truncated, empty repo name), when the effective deploy mode is computed, then it is `human` and the reason is logged. The same holds for every gate: an open or unreadable breaker makes the effective mode `human` whatever the flag says. An invalid flag value also gives `human`.
- **AC4**: Given a production deploy of version V fails its smoke test (not any earlier step), when the rollback job runs, then it picks the most recent production deployment, other than V, that has a `success` status, and redeploys that version. "Last good" is never just the previous tag.
- **AC5**: Given no such version exists, when the rollback job runs, then it redeploys nothing and only opens the incident issue.
- **AC6**: Given a rollback already ran for the failed run (an issue with marker `<!-- rollback-for: <run id> -->` exists), or the failing run is itself a rollback (`rollback=true`), when the rollback job runs again, then it does nothing. A failed rollback never triggers another rollback.
- **AC7**: Given a failed production deploy, whether the rollback worked, failed or had no target, then exactly one incident issue is opened with labels `incident` and `needs-human`, the marker from AC6, the failed version, the target version (or "none"), the rollback result and the run link.
- **AC8**: Given the failed release added Flyway files under `app/src/main/resources/db/migration/` that the target version lacks, when the incident issue is written, then it lists them and says the database was not reverted and a person must check compatibility. The rollback is still tried, and its own smoke test decides whether it worked.
- **AC9**: Given the failed deploy ran in `agent` mode (actor was the gatekeeper), when the incident issue is opened, then it also carries `autonomy-paused`, which opens the breaker until a person closes it. In other modes the label is not added.
- **AC10**: Given mode `human` or unset, `./mvnw verify` is unchanged and a person-started production deploy behaves as before, except that a failed smoke test now rolls back and opens an incident.

## Design

No Java, DTO, Flyway or UI change. Scripts are plain bash that read the GitHub API through `gh`, same style as the existing gate scripts and tests.

- **Agent may write** (`tools/gates/`, then `docs/`):
  - `check-deploy-actor.sh`: env `ACTOR`, `PROD_APPROVERS`, `GATEKEEPER_LOGIN`, `GATE_MODE*`; exit 0 or 1 (AC1).
  - `circuit-breaker.sh`: prints `open` or `closed`; exits non-zero when unreadable (AC2). `effective-mode.sh <gate>`: calls `resolve-mode.sh` and the breaker, prints `human` on any failure (AC3).
  - `pick-rollback-target.sh <failed-version>`: reads production deployments and their statuses, prints the version from the deployment description, or nothing (AC4, AC5).
  - `rollback-guard.sh <run-id>` (AC6) and `render-incident.sh` (builds the issue body, including the migration list from `git diff --name-status` between the two tags, AC7 to AC9).
  - Tests: one `test-*.sh` per script with a stubbed `gh` and canned JSON.
- **Maintainer implements** (human-owned; lands after the scripts):
  1. `.github/workflows/deploy.yml`: replace the inline approver loop and the same check in `deploy/preflight.sh` with `check-deploy-actor.sh`; add input `rollback` (default false); add a `rollback` job with `needs: deploy`, `if: always() && needs.deploy.outcome == 'failure' && inputs.environment == 'production' && !inputs.rollback`, and a step condition so it acts only when the smoke step failed. It runs the guard, the picker, a nested deploy of the target with `rollback=true`, and opens the incident issue. Permissions limited to `issues: write`, `deployments: write`, `contents: read`.
  2. Every gate workflow computes its mode through `effective-mode.sh`.
  3. Repository labels `incident` and `autonomy-paused` (Terraform).
  4. The gatekeeper login comes from the same source as spec 020 (`GATEKEEPER_LOGIN`).
- **Order**: scripts and tests first (agent PR), then workflow and label changes (maintainer PR). The dispatch of production by the gatekeeper after staging, and its decision logic, are not in this spec.

## Test plan

Agents have no Docker, no secrets and no deploy access, so every automated test uses a stubbed `gh`. They run in the existing CI bash-test step.

| AC | Test type | Where |
|---|---|---|
| AC1 | Bash table test (actor × mode × approvers, empty login) | `tools/gates/test-check-deploy-actor.sh` |
| AC2, AC3 | Bash test with canned JSON: none, one, many, API error, bad JSON, full page, invalid flag | `tools/gates/test-circuit-breaker.sh`, `tools/gates/test-effective-mode.sh` |
| AC4, AC5 | Bash fixtures: several deployments, failed version excluded, success anywhere in status history, only failures, none | `tools/gates/test-pick-rollback-target.sh` |
| AC6 | Bash test: marker present, `rollback=true`, first run | `tools/gates/test-rollback-guard.sh` |
| AC7 to AC9 | Bash golden-output test of the issue body and labels, with and without migrations, agent and other actor | `tools/gates/test-render-incident.sh` |
| AC10 | CI green; workflow diff review | maintainer PR checklist |

**Not proven yet** (nothing here can run without a live failure): the real `deploy.yml` wiring, a rollback against Render, and issue creation. The maintainer should prove them once on staging, by deploying a version that fails its smoke test on purpose, and record the run in the PR. Production is never failed on purpose.

## Out of scope

- The gatekeeper dispatching the production deploy and its decision rules, the 2-a-day deploy cap, and Sentry checks (a later spec; until then nothing starts a deploy as the gatekeeper).
- Other breaker triggers (red `main` after an autonomous merge, two reverts in 7 days); only a rollback from agent mode opens it here.
- Reverting database migrations; Terraform changes to the production environment.
- Setting any gate to `agent`, and docs or ADR updates beyond a note in `docs/guides/governance.md`.

## Risks and open questions

- Rollback now also runs for person-started deploys (AC10), since ADR 0009 removed the approval. Reviewer to confirm, or limit it to `agent` mode.
- Old code against a newer schema may fail. Additive migrations should work, but this is not guaranteed; the post-rollback smoke test and the incident issue are the only safety net.
- "Last good" relies on deployment statuses; a version deployed before statuses were recorded is never a target.
- The breaker is an issue label, so anyone with triage rights can close it. Closing it is the intended human reset.
- The scripts exceed one small PR if all are written together; the implementer should split them (actor and breaker first, then rollback).
