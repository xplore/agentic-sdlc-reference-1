# Spec 017: Gate modes 3/5: Gate 1 (spec) in agent mode

| | |
|---|---|
| Issue | #76 (third of five; depends on #74 / spec 015 and #75 / spec 016; analysis in `docs/proposal/gate-mode-flag-analysis.md`, section 3.4) |
| Status | Draft |
| Author | Spec agent |

## Problem

Today a person merges every spec PR and then adds `agent:implement`. Specs are cheap to correct, so Gate 1 is the first gate to hand to an agent. This slice adds a deterministic spec policy script, a workflow that acts on the gatekeeper's decision when `GATE_MODE_SPEC` is `agent`, and (in every mode) automatic `agent:implement` after a spec PR merges.

## Acceptance criteria

Spec policy items (ids used in output): `spec_only`, `template_sections`, `criteria_testable`, `tests_mapped`, `tests_will_run`, `no_open_markers`, `issue_linked`, `checks_green`, `review_verdict`, `blocking_labels`, `daily_cap`.

- **AC1**: Given a spec file and facts where every item holds, when `check-spec-policy.sh` runs, then it exits 0 and prints JSON with `"result":"pass"` and one entry per item (`id`, `ok`, `detail`), all `ok:true`.
- **AC2**: Given any item fails alone, when it runs, then it exits 1, prints `"result":"escalate"`, and the failing item has `ok:false` with a reason. Fixtures: the PR changes a path outside `specs/`; a template section is missing (Problem, Acceptance criteria, Design, Test plan, Out of scope, Risks); an AC is not in Given/When/Then form; an AC id has no row in the test plan; a test location is not a Java `*Test`/`*IntegrationTest`, a Vitest `*.test.ts(x)`, a Playwright class under `e2e/`, or `tools/**/test-*.sh`; the spec contains `TBD`, `TODO` or `OPEN:`; no linked issue; a red or missing required check on the head SHA; no review verdict on the head SHA, or one with blocking items; label `security`, `needs-human` or `governance`; 5 or more autonomous merges today.
- **AC3**: Given malformed JSON, an unreadable spec or a missing fact, when it runs, then it exits 2 with a message on stderr and prints no `pass` result. Missing facts never count as passing.
- **AC4**: Given `GATE_MODE_SPEC` resolves to `agent`, the policy passes and the gatekeeper decides `approve` for the current head SHA, when the gate-spec workflow runs on a `claude/*-spec-*` PR, then it squash-merges the PR with the gatekeeper token and then adds `agent:implement` to the linked issue with that same token.
- **AC5**: Given mode `agent` and the policy fails, or the gatekeeper answers `escalate`, malformed output, or another head SHA, when the workflow runs, then it merges nothing, adds `needs-human` to the PR and the issue, and posts one comment with the policy table and reasons.
- **AC6**: Given mode `agent`, policy passes and the gatekeeper answers `request-changes`, when the workflow runs, then it merges nothing and posts one comment that starts with `@claude` and lists the reasons. Given two such comments already exist for this PR, then it adds `needs-human` instead.
- **AC7**: Given mode `human` or `shadow`, when the workflow runs on a spec PR, then it does not merge, label, approve or comment, and does not call the gatekeeper agent.
- **AC8**: Given a spec PR (`claude/*-spec-*`) is merged by anyone, in any mode, when the merge completes, then `agent:implement` is added to the linked issue, once; if the label is already present, nothing happens. A closed unmerged PR, or a non-spec PR, adds nothing.
- **AC9**: Given the workflow file, then the gatekeeper token is created only in the job that merges and labels; the agent job has a read-only token and no OIDC; and the workflow never runs code from the pull request (base branch checkout only).
- **AC10**: Given mode `human` or unset, then behaviour is unchanged except AC8, and `./mvnw verify` is unchanged.

## Design

Human-owned paths (`.github/`, `.claude/`, `infra/`) are implemented by the maintainer in their own PRs; the implementer agent may only write under `tools/`.

- **Agent may write** (`tools/gates/`):
  - `check-spec-policy.sh <spec.md> <facts.json>`: pure bash plus `jq`, no network, no write. Exit 0 pass, 1 escalate, 2 invalid input.
  - `gather-spec-facts.sh <owner/repo> <pr>`: read-only `gh api` GETs, reusing the helpers of `gather-facts.sh` for checks, review verdict, labels and the autonomous-merge count; adds the changed paths and the spec file.
  - `test-check-spec-policy.sh` with `tools/gates/fixtures/spec/*` (one passing, one per failing item, malformed cases); `test-gather-spec-facts.sh` with a stubbed `gh`.
- **Maintainer implements**:
  - `.github/workflows/gate-spec.yml`, triggered by `workflow_run` of CI, Security and Agent review on `claude/*-spec-*` branches. Jobs as in `gate-merge.yml`: mode (composite action, gate `spec`), policy (read), gatekeeper (read-only), act (gatekeeper App token: merge, labels, comment).
  - `.github/workflows/spec-merged.yml`, triggered by the push to main that changes `specs/`; it finds the merged PR behind that commit and acts only on a `claude/*-spec-*` head branch of this repository (not `pull_request_target`, which GitHub blocks by default in public repositories since 2026-12-02); adds `agent:implement` with the gatekeeper token. Reason: events caused by `GITHUB_TOKEN` do not start `agent-implement.yml`, so an App token is required.
  - `.claude/agents/gatekeeper.md`: add a spec mode (is each criterion a faithful, testable answer to the issue; do the named tests exist or will they be created; are the open questions settled). Same structured output as for merges.
  - Terraform ruleset `bypass_actors` for the gatekeeper app, only when the effective spec or merge mode is `agent`.
  - `ci.yml` runs the new tests and shellcheck; static test `tools/gates/test-gate-spec-readonly.sh` for AC7 and AC9.
- No Java, DTO, Flyway or UI change. Hooks, deny rules and `CLAUDE.md` stay unchanged.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1 to AC3 | Bash table test with fixtures (CI) | `tools/gates/test-check-spec-policy.sh` |
| AC1, AC2 (fact gathering) | Bash test with stubbed `gh`; static check for non-GET verbs | `tools/gates/test-gather-spec-facts.sh` |
| AC4 to AC6 | Static check of the workflow's verbs per mode, then a manual run on a real spec PR with `GATE_MODE_SPEC=agent`, recorded in the maintainer PR | `tools/gates/test-gate-spec-readonly.sh`; manual |
| AC7 | Static check: no write step runs unless mode is `agent`; mode resolution from spec 015 | `tools/gates/test-gate-spec-readonly.sh`, `tools/gates/test-resolve-mode.sh` |
| AC8 | Static check of the trigger and condition, then a manual spec merge in `human` mode | `tools/gates/test-gate-spec-readonly.sh`; manual |
| AC9 | Static text check of token scope and checkout | `tools/gates/test-gate-spec-readonly.sh` |
| AC10 | PR diff review; CI green | PR checklist |

## Out of scope

- Merge and deploy gates acting (slices 4/5 and 5/5), caps being enforced by a counter (`daily_cap` only reads a count from facts), circuit breaker, a shadow-mode decision comment for specs, metrics, docs and ADR 0009.
- Changing the flag or its Terraform values; creating the App.
- Specs that touch anything outside `specs/` (always escalated to a person).

## Risks and open questions

- An agent approving the spec that an agent wrote removes the human check on intent. Reviewer to confirm Gate 1 may go to `agent` before shadow data exist for specs (this slice has no spec shadow mode).
- `tests_will_run` checks the shape and location of test names, not that they exist yet; the implementer creates them. Reviewer to decide if that is enough.
- The "open questions settled" rule is partly semantic: the script only catches markers, the gatekeeper agent judges the rest.
- Merging needs the gatekeeper in the ruleset `bypass_actors`; the maintainer must apply that before the first `agent` run.
- AC8 uses an App token so the label triggers `agent-implement.yml`; a person merging in `human` mode still gets the label automatically. Reviewer to confirm this is wanted.
- Bash tests in CI are the only automation; the Maven gates do not cover this slice.
