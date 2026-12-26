# Spec 024: Gate modes, the gatekeeper starts production deploys, and more breaker triggers

| | |
|---|---|
| Issue | #78 (second spec; continues [spec 023](023-gate-deploy-agent-mode.md); tracking #79) |
| Status | Approved when this file is on `main` (merging its PR is Gate 1) |
| Author | Spec agent |

## Problem

Spec 023 lets `deploy.yml` accept the gatekeeper app in `agent` mode, rolls back a failed production smoke test, and opens the circuit breaker after a failed gatekeeper-started deploy. Nothing yet *starts* such a deploy, and the breaker has only that one trigger. This spec adds both: rules-only dispatch of production after staging, and two more triggers. No agent judgement is involved. The mode stays `human` after this lands, so nothing dispatches until the owner sets `agent` in Terraform.

## Acceptance criteria

"Mode" is `tools/gates/effective-mode.sh deploy` (spec 023 AC3), so an open or unreadable breaker already gives `human`. "Version" is the release tag `vX.Y.Z` that just passed its staging smoke test.

- **AC1**: Given mode `agent` and every condition of AC3 holds, when the decision runs, then the action is `dispatch`.
- **AC2**: Given every condition holds but the mode is `shadow`, then the action is `record` (the reasons are logged, nothing is started). Given mode `human`, then it is `none` and nothing else is read.
- **AC3**: Given mode `agent`, when any one of these is false, then the action is `human` and the reason names it:
  1. the version is the latest GitHub release and is newer (semver) than the version running in production, which is the newest production deployment with a `success` status, rollbacks included (so after v1.2.3 was rolled back to v1.2.2, a green v1.2.4 is allowed once the `incident` issue is closed);
  2. its staging deployment has a `success` status;
  3. every required check on the head of `main` completed with `success` (`REQUIRED_CHECKS`, same default as `gather-facts.sh`). The workflow first waits for running checks, for at most 20 minutes; still running after that counts as false;
  4. no open issue is labelled `incident`;
  5. the Flyway files added under `app/src/main/resources/db/migration/` between the production version and this one contain no `DROP`, `RENAME`, `TRUNCATE`, `DELETE FROM` or `ALTER COLUMN … TYPE` (same pattern as the merge policy);
  6. fewer than 2 production deployments in the last 24 hours were started by the gatekeeper;
  7. no production deployment of this version exists yet, in any state, so a rolled-back version is not retried by itself.
- **AC4**: Given any fact cannot be read (API error, malformed or truncated JSON, a list that was not read to its last page, missing tag, a production tag that is not an ancestor of the version, no production version yet, empty repo or login), when the decision runs, then the action is `human` with the reason, never `dispatch`. Exit status is 0 for every decision.
- **AC5**: Given a production deploy is recorded, then its deployment carries `payload.actor` = the account that started the run; the cap in AC3.6 counts only descriptions that match `vX.Y.Z` exactly with `payload.actor` equal to a non-empty gatekeeper login. Rollback deployments carry no actor and are not counted.
- **AC6**: Given the action is `dispatch`, when the dispatch step runs, then it starts `deploy.yml` with `environment=production` and `version=<version>` using the gatekeeper app's token, so the actor seen by `check-deploy-actor.sh` is the app. Given any other action, nothing is started.
- **AC7** (red `main`): Given the head of `main` is red and the oldest commit of the unbroken red run ending at the head was merged by the gatekeeper (`merged_by`, or the `gate:auto` label, as in `count-autonomous-merges.sh`), when the breaker check runs, then an issue labelled `autonomy-paused` and `needs-human` is opened that names the commit. Given a person's merge began the red run, that commit is older than 24 hours, or the head is green, then nothing is opened.
- **AC8** (reverts): Given at least 2 commits on `main` in the last 7 days whose subject starts with `Revert "`, `revert:` or `revert(scope):`, then the same kind of issue is opened that names them. Given fewer than 2, nothing is opened.
- **AC9** (when the triggers stay quiet or fail):
  1. An `autonomy-paused` issue is already open: nothing is opened.
  2. Closing an `autonomy-paused` issue is a person's decision to resume. Commits on `main` from before the newest such closing don't count for AC7 or AC8, so the same evidence never opens a second issue.
  3. All three gate modes are `human`: nothing is read or opened, because there is no autonomy to pause.
  4. The facts can't be read: no issue is opened and the job fails, so the problem shows.
- **AC10**: Given `TARGET_ENV=staging`, when `render-incident.sh body` runs, then the first line after the marker says "Staging deploy failed its smoke test."; unset or `production` gives today's text.
- **AC11**: Given a person starts a production deploy, or any mode is `human`, then behaviour is unchanged. `./mvnw verify` is unchanged.

## Design

No Java, DTO, Flyway or UI change. Plain bash through `gh`, same style as `tools/gates/`. Every decision script is pure (facts in, JSON out) and a separate script gathers facts with read-only `gh api` GETs.

- **Agent may write** (`tools/gates/`, tests, then a note in `docs/guides/governance.md`):
  - `gather-deploy-facts.sh <repo> <version>` builds the facts JSON; `decide-deploy.sh <mode> <facts.json>` prints `{action: dispatch|record|human|none, reasons: [...]}` (AC1 to AC4). Required-check names and the destructive pattern come from one definition shared with the merge policy; a parity test fails if they drift.
  - `dispatch-deploy.sh <version>`: `gh workflow run deploy.yml -f environment=production -f version=…`; refuses unless the decision file says `dispatch` (AC6).
  - `gather-breaker-facts.sh` and `decide-breaker.sh` print `{trip: bool, reason}` (AC7 to AC9); `open-breaker-issue.sh` writes the issue.
  - `render-incident.sh`: read `TARGET_ENV` (AC10). `rollback.yml` already sets it.
- **Maintainer implements** (human-owned; lands after the scripts):
  1. `.github/workflows/gate-deploy.yml` (`workflow_call` with `version`, plus `workflow_dispatch` with `version` to retry by hand). Reads use `github.token` (`contents`, `deployments`, `checks`, `issues`, `pull-requests`: read). Only the dispatch step mints an app token with `permission-actions: write`, so the app key never reaches the read steps.
  2. `release.yml`: add job `gate-deploy` with `needs: [release-please, deploy-staging]` and `if: needs.deploy-staging.result == 'success'`. It runs **in the same run** after staging, so it waits for no event. Its first step waits for the checks on `main` (AC3.3). The dispatch comes from the app token, so GitHub does start `deploy.yml`.
  3. `deploy.yml`: add `payload: {actor: <triggering_actor>}` to the production deployment record (AC5).
  4. `.github/workflows/breaker-watch.yml`: `workflow_run` of CI on `main` plus an hourly `schedule`; `issues: write`, `contents/pull-requests/checks: read`. One `concurrency` group without cancelling, so two runs can't both find no open issue and open one each. It never waits on an `issues` or `labeled` event, because events from the default token are ignored.
  5. The app needs one more permission, `actions: write`, because reads use `github.token`. The owner grants it in the app's settings (Terraform can't), and the dispatch step fails with a clear message without it. The owner sets the gate to `agent` in Terraform; not part of this work.
- **Order**: four PRs. (1) Agent: AC1 to AC4, the counting half of AC5, and AC10 (facts, decision, tests). (2) Agent, after (1): AC6. (3) Agent: AC7 to AC9. (4) Maintainer: workflows and app permissions, then a staging check: run `gate-deploy.yml` by hand in `shadow` and read its log.

## Test plan

Agents have no Docker, secrets or deploy access and can't run shell scripts: every test stubs `gh` with canned JSON, and CI's "Guardrail hook tests" job runs every `tools/gates/test-*.sh`. The PR says CI is their first run.

| AC | Test type | Where |
|---|---|---|
| AC1, AC2 | Bash table test: mode × all-true facts | `tools/gates/test-decide-deploy.sh` |
| AC3 | One fixture per failing condition, plus boundary cases (1 vs 2 deploys, version equal to production, `inactive` after `success`) | `tools/gates/test-decide-deploy.sh` |
| AC4 | Facts with each field missing, malformed, truncated | `tools/gates/test-decide-deploy.sh`, `tools/gates/test-gather-deploy-facts.sh` |
| AC5 | Deployments list with actors, rollbacks, GitHub environment deployments | `tools/gates/test-gather-deploy-facts.sh`; payload text check in `tools/gates/test-rollback-wiring.sh` style for `deploy.yml` |
| AC6 | Stub `gh`: records the call for `dispatch`, none otherwise | `tools/gates/test-dispatch-deploy.sh` |
| AC7 to AC9 | Fixtures: red run by gatekeeper, by person, green head, 1 vs 2 reverts, unreadable, already open, evidence from before the last closed issue, all modes `human` | `tools/gates/test-decide-breaker.sh`, `test-gather-breaker-facts.sh` |
| AC10 | Golden output | `tools/gates/test-render-incident.sh` |
| AC11 | CI green; workflow diff review | maintainer PR checklist |

**Not proven yet**: the real dispatch by the app, `deploy.yml` accepting it, and the workflows themselves. Only text checks and a `shadow` run on staging cover them. Nothing may fail production on purpose.

**Cancelled checks** count as neither red nor green for AC7: a newer commit replaced the run.

**Dry run** (added with the workflow): `gate-deploy.yml` started by hand decides as in `shadow` unless `dry_run` is switched off, so the rules can be checked on real data while the gate is `human`. `check-runs.sh` is the one reader of check results; the breaker uses it too.

## Out of scope

- Setting any gate to `agent`; Terraform changes to gate modes.
- Sentry checks and any agent judgement about whether to deploy.
- Reverting database migrations; changing the rollback itself.
- Auto-retrying a version after a rollback.

## Risks and open questions

- The wait for `main` (AC3.3) can run out on a slow day. A person then starts the deploy or runs `gate-deploy.yml` again.
- The destructive-SQL pattern is a heuristic; a rename hidden in other SQL passes. Same weakness as the merge policy.
- "Red run by a gatekeeper merge" misses a red run that began with a person's merge. Intended: only autonomy is paused.
- Revert detection by commit subject misses reverts with edited titles.
- The 2-a-day cap relies on `payload.actor`; deploys before that field exists count as 0.
