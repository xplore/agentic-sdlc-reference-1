# Spec 016: Gate modes 2/5: merge policy checks, gatekeeper agent and shadow mode

| | |
|---|---|
| Issue | #75 (second of five; depends on #74 / spec 015; analysis in `docs/proposal/gate-mode-flag-analysis.md`, section 3.3) |
| Status | Draft |
| Author | Spec agent |

## Problem

Before any agent may decide a merge, the deterministic preconditions must exist as a tested script, a read-only gatekeeper agent must exist, and the agent's decisions must be measured against what people actually do. This slice adds those three things and runs them in `shadow` mode only: a person still merges every PR, and nothing is merged, labelled or dispatched by the gatekeeper.

## Acceptance criteria

Policy items (ids used in output): `checks_green`, `review_verdict`, `spec_and_size`, `ci_fixer_attempts`, `blocking_labels`, `human_owned_paths`, `destructive_migration`, `daily_cap`.

- **AC1**: Given a facts file where every policy item holds, when `check-merge-policy.sh` runs, then it exits 0 and prints JSON with `"result":"pass"` and one entry per item (`id`, `ok`, `detail`), all `ok:true`.
- **AC2**: Given a facts file where any item fails, when it runs, then it exits 1, prints `"result":"escalate"`, and the failing items have `ok:false` with a reason. Fixtures cover each item failing alone: a red or missing required check on the head SHA; no review verdict on the head SHA, or a verdict with blocking items; no linked issue, no merged spec, or 400 or more changed lines; 3 or more CI-fixer attempts; label `security`, `needs-human` or `governance`; a changed path under `.github/`, `.claude/`, `infra/`, `config/`, `deploy/`, `CLAUDE.md`, `AGENTS.md` or `CODEOWNERS`; a migration containing `DROP` or `RENAME`; 5 or more autonomous merges today.
- **AC3**: Given an additive migration (`CREATE TABLE`, `ADD COLUMN`, `CREATE INDEX`), when it runs, then `destructive_migration` is `ok:true`.
- **AC4**: Given malformed JSON or a missing required fact, when it runs, then it exits 2 with a message on stderr and prints no `pass` result. Missing facts never count as passing.
- **AC5**: Given the script, then it makes no network call and no write; `gather-facts.sh <repo> <pr>` builds the facts file using only read-only `gh api` GET calls.
- **AC6**: Given `.claude/agents/gatekeeper.md`, then its tools are limited to Read, Grep, Glob and read-only `gh pr view|diff`, `gh issue view`; it has no Edit, Write, merge, approve, deploy or label tool; and its documented output is one of `approve`, `request-changes`, `escalate` plus a reason for each policy item.
- **AC7**: Given `GATE_MODE_MERGE` resolves to `shadow` and CI, Security and the review have finished on a `claude/*` PR, when the gate workflow runs, then it posts or updates exactly one comment titled "Gate decision (shadow)" with the policy table, the gatekeeper decision, reasons and the head SHA. If the preconditions fail, the decision is `escalate` and the agent is not called.
- **AC8**: Given mode `human`, then the workflow does nothing. Given mode `agent`, then it also does nothing in this slice (acting is slice 3/5). In every mode it makes no merge, label, review-approval or dispatch call.
- **AC9**: Given merged and closed `claude/*` PRs with a "Gate decision (shadow)" comment in the window, when the metrics report runs, then it shows shadow decisions by type, and agreement: `approve` counts as agreed when a person merged the PR without a later `claude/` rework commit; `request-changes` or `escalate` counts as agreed when the PR was reworked, labelled `needs-human` or closed unmerged.
- **AC10**: Given no shadow comments in the window, then the metrics section shows `n/a`, not an error.

## Design

Human-owned paths (`.claude/`, `.github/`) are implemented by the maintainer in their own PRs; the implementer agent may only write under `tools/`.

- **Agent may write** (`tools/gates/`, `tools/metrics/`):
  - `check-merge-policy.sh <facts.json>`: pure bash plus `jq`. Facts: head SHA, required checks (name, conclusion, sha), review verdict (sha, blocking count), linked issue, spec merged, changed lines, changed paths, migration file contents, labels, CI-fixer attempts, autonomous merges today. Exit 0 pass, 1 escalate, 2 invalid input.
  - `gather-facts.sh <owner/repo> <pr>`: read-only `gh api` GETs, emits the facts JSON. The review verdict is parsed from the reviewer summary comment (`✅` / `⚠️` / `❌`) and the attempt count from `[ci-fix]` commits.
  - `test-check-merge-policy.sh` plus `tools/gates/fixtures/*.json` (one passing, one per failing item, malformed cases), same style as `test-resolve-mode.sh`. `gather-facts.sh` is tested against canned `gh` output via a stub on `PATH`.
  - `tools/metrics/agent-metrics.sh`: new "Gate decisions (shadow)" section and a bats-style check in a new `tools/metrics/test-shadow-metrics.sh` using canned JSON.
- **Maintainer implements** (human-owned): `.claude/agents/gatekeeper.md` (read-only, structured output); `.github/workflows/gate-merge.yml` on `workflow_run` completion of CI, Security and Agent review, using the `gate-mode` composite action from spec 015 with gate `merge`, `permissions: pull-requests: write` only for the comment, and the gatekeeper token not needed yet; `ci.yml` runs the new tests and shellcheck; a static test `tools/gates/test-gate-merge-readonly.sh` that fails on merge, approve, label or dispatch verbs (same approach as AC8 of spec 015).
- No Java, DTO, Flyway, UI or Terraform change. Hooks and deny rules stay unchanged.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1 to AC4 | Bash table test with fixtures (CI) | `tools/gates/test-check-merge-policy.sh` |
| AC5 | Bash test with stubbed `gh`; static check for non-GET verbs | `tools/gates/test-gather-facts.sh` |
| AC6 | Static text check of the agent file | `tools/gates/test-gatekeeper-agent.sh` |
| AC7 | Static check of the workflow, then a manual run on a real `claude/*` PR in shadow mode | `tools/gates/test-gate-merge-readonly.sh`; recorded in the maintainer PR |
| AC8 | Static check (no write verbs) plus the mode-resolution test from spec 015 | `tools/gates/test-gate-merge-readonly.sh` |
| AC9, AC10 | Bash test with canned PR and comment JSON | `tools/metrics/test-shadow-metrics.sh` |

## Out of scope

- Acting on a decision (merge, `@claude` change request, `needs-human`), the gatekeeper token, ruleset `bypass_actors`, caps being enforced by a counter (`daily_cap` only reads a count from facts), circuit breaker, spec and deploy gates, release-PR rules, docs and ADR 0009.
- Changing the mode flag or its Terraform.

## Risks and open questions

- Depends on spec 015 being implemented (resolver and composite action).
- Parsing the reviewer's free-text verdict is brittle. Reviewer to decide whether the reviewer agent should add a machine-readable marker (a human-owned change).
- "Agreement" is a heuristic: a person may merge for other reasons than the gatekeeper's. Reviewer to confirm the definition in AC9.
- Destructive-migration detection by keyword (`DROP`, `RENAME`) can over-escalate; that is the safe direction.
- The agent run uses model calls on every `claude/*` PR in shadow mode; confirm the cost is acceptable.
- The Maven gates do not cover this slice; Bash tests in CI are the only automation.
