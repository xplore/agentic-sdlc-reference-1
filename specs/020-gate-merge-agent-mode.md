# Spec 020: Gate modes 4/5: Gate 2 (merge) in agent mode

| | |
|---|---|
| Issue | #77 (fourth of five; depends on #74 / spec 015, #75 / spec 016; analysis in `docs/proposal/gate-mode-flag-analysis.md`) |
| Status | Draft |
| Author | Spec agent |

## Problem

A person merges every `claude/*` PR. With `GATE_MODE_MERGE=agent` the gatekeeper app should squash-merge PRs that pass the deterministic policy and get an `approve` decision. This is the riskiest step, so the spec adds three safeguards: a real daily cap, merging only the approved head SHA, and no merge on always-human paths. Today `gather-facts.sh` hard-codes `autonomous_merges_today: 0`, so `daily_cap` can never trigger (finding from the review of PR #90). That must be fixed before any gate is set to `agent`.

## Acceptance criteria

- **AC1**: Given N distinct PRs merged in the last 24 hours (rolling window) that count as autonomous, when `gather-facts.sh` and `gather-spec-facts.sh` run, then `autonomous_merges_today` equals N. A merged PR counts if its `merged_by.login` equals the gatekeeper login **or** it has the `gate:auto` label (the union; a PR matching both is counted once). The gatekeeper login is not hard-coded: the helper reads it from the `GATEKEEPER_LOGIN` input, which the workflow sets from the app token step's `app-slug` output plus `[bot]`. There is one cap for both gates: spec-gate merges and merge-gate merges count against the same daily 5. Both gates add `gate:auto` when they merge: the merge-gate act step (AC4) and the spec-gate act step (slice 3, #76 part B).
- **AC2**: Given the count cannot be determined, when the facts are gathered, then the script exits non-zero and writes no facts file, so the gate escalates. The count is never defaulted to 0. This covers: an API error, malformed JSON, a result that may be truncated, and an empty or unset `GATEKEEPER_LOGIN`. A page may be truncated only when it is full (100 items) **and** its oldest `updated_at` is still inside the 24-hour window, because older merges may exist; then the helper reads the next page, up to a fixed limit of 5 pages, and fails closed past that. A full page whose oldest `updated_at` is older than the window is complete and is counted normally. `merged_by` is read (`GET pulls/{n}`) only for PRs whose `merged_at` is inside the window, at most 50 such detail reads per run; more than 50 fails closed. PRs merged outside the window cause no detail reads.
- **AC3**: Given 5 autonomous merges in the window, when `check-merge-policy.sh` runs on an otherwise passing PR, then `daily_cap` is `ok:false` and the result is `escalate`. Given 4, then it is `ok:true`. A sixth merge attempt therefore escalates.
- **AC4**: Given `GATE_MODE_MERGE=agent`, the policy passes and the gatekeeper answers `approve` for the current head SHA, when the gate-merge workflow runs on a `claude/*` PR, then it squash-merges with `sha=<approved head>`, then adds the `gate:auto` label and posts one "Gate decision (agent)" comment (policy table, reasons, head SHA). If the merge succeeds and the label or comment then fails, the merge stands: the step logs the failure in the job summary and exits zero for the merge. The cap still counts the PR through `merged_by`.
- **AC5**: Given a push after the decision, so the PR head differs from the approved SHA, when the merge call runs, then GitHub rejects it (409), nothing is merged, and the workflow escalates with `needs-human` and a comment. The merge call always passes the SHA explicitly.
- **AC6**: Given a PR touches any path under `.github/`, `.claude/`, `infra/`, `config/`, `deploy/`, `CLAUDE.md`, `AGENTS.md` or `CODEOWNERS`, or has the `security` label, when the gate runs in `agent` mode, then it merges nothing and escalates, whatever the gatekeeper answers (the gatekeeper is not even called). Enforced through `check-merge-policy.sh` (`human_owned_paths`, `blocking_labels`).
- **AC7**: Given policy failure, gatekeeper `escalate`, malformed output, or an `approve` for another SHA, when the workflow runs in `agent` mode, then it merges nothing, adds `needs-human` to the PR, and posts one comment with the policy table. Given `request-changes`, it posts one comment that starts with `@claude` and lists reasons; after two such comments it adds `needs-human` instead. The request-changes count is the number of the PR's comments whose body starts with the marker `<!-- gate-request-changes -->` and whose author is the gatekeeper login; every request-changes comment carries that marker. The policy job passes the count to `decide-merge.sh` as input.
- **AC8**: Given `GATE_MODE_MERGE` resolves to `human` or `shadow` (including unset and invalid values), when the workflow runs, then no merge call, label, approval or `@claude` comment is made. Acting requires the exact value `agent`.
- **AC9**: Given a release-please PR (branch `release-please--*`), when mode is `agent`, then it merges only if the commits since the last release include a `feat` or `fix`; otherwise it escalates. The policy job reads, read-only, the commit subjects between the last release tag and the head and passes them as `release-commits.json` to `decide-merge.sh`. It still escalates on the human-owned-path rule where it applies.
- **AC10**: Given the workflow file, then the gatekeeper token is created only in the job that merges and labels; the agent job has a read-only token and no OIDC; and no PR code is checked out (base branch only).
- **AC11**: Given mode `human` or unset, `./mvnw verify` and the existing shadow behaviour are unchanged.
- **AC12**: Given Terraform with the effective merge mode `agent`, then the ruleset `bypass_actors` includes the gatekeeper app for pull requests only; in any other mode it does not.
- **AC13**: Given two approved PRs and a count of 4, when both gates act, then exactly one merges and the other escalates on `daily_cap`. The act jobs of `gate-merge.yml` and `gate-spec.yml` share one repository-wide concurrency group, `gate-act`, with `cancel-in-progress: false`. Inside the act job, `count-autonomous-merges.sh` is run again right before `merge-approved.sh`; if the count is 5 or more, the job escalates without merging.
- **AC14**: Given an act job is cancelled (dropped from the `gate-act` queue or cancelled by hand), then nothing is merged for that PR. The PR gets `needs-human` and one comment saying the gate was busy and a person must decide or re-run the gate.

## Design

The implementer agent may only write under `tools/`. Human-owned paths are done by the maintainer in their own PRs.

- **Agent may write** (`tools/gates/`):
  - `gather-facts.sh` and `gather-spec-facts.sh`: replace the hard-coded `0` with a shared helper (`count-autonomous-merges.sh`). It does read-only `gh api` GETs of closed PRs on `main` sorted by update time, with `per_page=100`, filters `merged_at` in the last 24 hours and keeps PRs whose `merged_by.login` equals `$GATEKEEPER_LOGIN` or that carry the `gate:auto` label (deduplicated by PR number), and fails closed on any error, an empty `GATEKEEPER_LOGIN`, or possible truncation: a page that is full and whose oldest `updated_at` is still inside the window triggers a read of the next page, up to 5 pages, and past that it fails closed. A full page reaching past the window edge is complete. Because a PR list does not carry `merged_by`, the helper reads it (`GET pulls/{n}`) only for PRs whose `merged_at` is inside the window (the list already carries `merged_at`), caps those detail reads at 50 and fails closed past that.
  - `merge-approved.sh <owner/repo> <pr> <approved-sha>`: the only write step. It calls `PUT pulls/{n}/merge` with `merge_method=squash` and `sha`, refuses to run unless `GATE_MODE_MERGE` is exactly `agent`, and maps 409 to a clear non-zero exit. After a successful merge, a failing label or comment is logged in the job summary and the script still exits zero for the merge. `decide-merge.sh` maps policy result plus gatekeeper output to one action (`merge`, `request-changes`, `escalate`), including the release-please rule. Its inputs include the request-changes comment count and `release-commits.json`.
  - Tests: `test-count-autonomous-merges.sh`, extended `test-check-merge-policy.sh`, `test-gather-facts.sh`, `test-gather-spec-facts.sh`, `test-merge-approved.sh`, `test-decide-merge.sh`, all with stubbed `gh` and canned JSON, same style as the existing tests.
- **Maintainer implements**:
  - Workflows that run the gather scripts set `GATEKEEPER_LOGIN` from the app token step's `app-slug` output plus `[bot]`. The real slug is only known once the owner runs the Gatekeeper check, whose summary prints it.
  - `.github/workflows/gate-merge.yml`: add an `act` job (gatekeeper App token from `GATEKEEPER_PRIVATE_KEY`) that runs only when mode is `agent`, calling the scripts above; extend `tools/gates/test-gate-merge-readonly.sh` so write verbs are allowed only in that job and only behind the `agent` condition.
  - `infra/modules/github/main.tf`: a conditional `bypass_actors` entry (`pull_request` mode only) when the merge mode is `agent`.
  - Both act jobs (`gate-merge.yml`, `gate-spec.yml`) use the concurrency group `gate-act` with `cancel-in-progress: false`, and recount with `count-autonomous-merges.sh` right before `merge-approved.sh`, escalating without merging at 5 or more. `tools/gates/test-gate-merge-readonly.sh` gets a static check that both act jobs use the `gate-act` group.
  - The spec-gate act step (slice 3, #76 part B) also adds the `gate:auto` label when it merges, as the merge-gate act step does.
  - The existing workflow-level per-branch concurrency groups (`gate-merge-<branch>`, `gate-spec-<branch>`) stay as they are. The new job-level `gate-act` group sits on the act jobs only.
  - Each gate workflow (`gate-merge.yml`, `gate-spec.yml`) gets an `act-dropped` job with `needs: act` and `if: always() && needs.act.result == 'cancelled'`. It sits outside the `gate-act` group and uses only `pull-requests: write` and `issues: write`. It adds `needs-human` and posts the "gate was busy" comment. It never merges. `tools/gates/test-gate-merge-readonly.sh` gets a static check that both workflows have an `act-dropped` job with that condition and that it makes no merge call.
  - Confirm the login from the first Gatekeeper check run before setting any gate to `agent`.
  - The policy job steps that produce the `decide-merge.sh` inputs, read-only: the request-changes comment count (marker `<!-- gate-request-changes -->`, author = gatekeeper login) and `release-commits.json` (commit subjects between the last release tag and the head).
- No Java, DTO, Flyway or UI change. Hooks and deny rules stay unchanged.

## Delivery

The implementer opens two PRs, each with `Refs #77`:

1. The counter and gather changes (AC1 to AC3, and the counting part of the AC13 serialization test).
2. Then `merge-approved.sh` and `decide-merge.sh` with their tests.

The maintainer's workflow and Terraform PR closes #77.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1, AC2 | Bash test with stubbed `gh` (counts, API error, malformed, truncated page: full page inside the window reads the next page, 5 full pages fail closed, full page entirely older than the window succeeds; PRs merged outside the window cause no detail reads, 51 in-window candidates fail closed; empty `GATEKEEPER_LOGIN` fails closed, login-only and label-only merges both counted, overlapping login and `gate:auto` sets counted once, spec-gate and merge-gate merges in one shared count) | `tools/gates/test-count-autonomous-merges.sh`, `tools/gates/test-gather-facts.sh`, `tools/gates/test-gather-spec-facts.sh` |
| AC3 | Bash table test with fixtures (4 passes, 5 and 6 escalate) | `tools/gates/test-check-merge-policy.sh` |
| AC4, AC5 | Bash test with stubbed `gh`: merge call carries `sha`, 409 handled, merge succeeds but label/comment fails (logged, exit zero); then a manual run on a real PR with mode `agent` | `tools/gates/test-merge-approved.sh`; manual, recorded in the maintainer PR |
| AC6 | Bash fixtures with carve-out paths and `security` label plus static check that the agent is not called on failure | `tools/gates/test-check-merge-policy.sh`, `tools/gates/test-decide-merge.sh` |
| AC7 | Bash table test of the decision mapping, with comment fixtures (marker and gatekeeper author counted; marker by another author or no marker not counted; 0, 1, 2 prior comments) | `tools/gates/test-decide-merge.sh` |
| AC8 | Bash test: `human`, `shadow`, unset, `AGENT`, `true` never reach the merge call; static check of the workflow | `tools/gates/test-merge-approved.sh`, `tools/gates/test-gate-merge-readonly.sh` |
| AC9 | Bash table test with `release-commits.json` fixtures (`feat`, `fix`, only `chore`/`docs`, empty) | `tools/gates/test-decide-merge.sh` |
| AC10 | Static text check of token scope and checkout | `tools/gates/test-gate-merge-readonly.sh` |
| AC11 | CI green; diff review | PR checklist |
| AC12 | `terraform validate` and plan review in the maintainer PR | `infra/` (human-owned) |
| AC13 | Bash test with a stubbed `gh` that runs the two act steps one after the other (count 4: first merges, second recounts 5 and escalates on `daily_cap`, no second merge call); static check that both workflows' act jobs use the `gate-act` group with `cancel-in-progress: false` | `tools/gates/test-merge-approved.sh`, `tools/gates/test-gate-merge-readonly.sh` |
| AC14 | Static check that both workflows have an `act-dropped` job with `needs: act`, the condition `always() && needs.act.result == 'cancelled'`, only `pull-requests: write` / `issues: write`, outside the `gate-act` group, and no merge call | `tools/gates/test-gate-merge-readonly.sh` |

## Out of scope

- Deploy gate (slice 5/5), circuit breaker (#78), spec gate changes, creating the App, changing the flag values, docs and ADR 0009.
- Merging PRs that touch human-owned paths or carry `security`, which always go to a person.
- Enforcing the cap with a stored counter; the cap is derived from merge history.
- Switching any gate to `agent`; the owner decides, after reviewing the shadow metrics.

## Risks and open questions

Decided at Gate 1:

- The window is a rolling 24 hours, not a calendar day (confirmed).
- Truncation is judged against the window: a full page escalates only if its oldest `updated_at` is inside the 24 hours, after reading up to 5 pages. Detail reads are limited to PRs merged inside the window, at most 50 per run, and the count fails closed past that.
- This spec owns the counter (AC1 to AC3); #78 reuses it.
- The count is the union of `merged_by` = gatekeeper login and the `gate:auto` label, so a merge made with the app token under another identity still counts.
- The cap is enforced by serializing the act jobs in the `gate-act` group and recounting before the merge (AC13).
- GitHub keeps only one pending job per concurrency group, so a dropped act job fails safe and visible (AC14): it never merges, and a person is told. A burst of more than two approvals at once sends the extras to a person. Accepted: that is the safe side, and the daily cap is 5.
- When to switch a gate to `agent` is the owner's decision in Terraform, not this spec's. Precondition: no gate may be set to `agent` until AC1 to AC3 are implemented.

Still open:

- Terraform `bypass_actors` lets the app skip code-owner approval; the maintainer must apply it before the first `agent` run.
- Bash tests in CI are the only automation; the Maven gates do not cover this slice.
