# Spec 020: Gate modes 4/5: Gate 2 (merge) in agent mode

| | |
|---|---|
| Issue | #77 (fourth of five; depends on #74 / spec 015, #75 / spec 016; analysis in `docs/proposal/gate-mode-flag-analysis.md`) |
| Status | Draft |
| Author | Spec agent |

## Problem

A person merges every `claude/*` PR. With `GATE_MODE_MERGE=agent` the gatekeeper app should squash-merge PRs that pass the deterministic policy and get an `approve` decision. This is the riskiest step, so the spec adds three safeguards: a real daily cap, merging only the approved head SHA, and no merge on always-human paths. Today `gather-facts.sh` hard-codes `autonomous_merges_today: 0`, so `daily_cap` can never trigger (finding from the review of PR #90). That must be fixed before any gate is set to `agent`.

## Acceptance criteria

- **AC1**: Given the gatekeeper app merged N PRs in the last 24 hours, when `gather-facts.sh` and `gather-spec-facts.sh` run, then `autonomous_merges_today` equals N. A merge counts if the PR's `merged_by` login is `taskflow-gatekeeper[bot]`.
- **AC2**: Given the merged-PR list cannot be read (API error, malformed JSON, or the result hits the page limit and may be truncated), when the facts are gathered, then the script exits non-zero and writes no facts file, so the gate escalates. The count is never defaulted to 0.
- **AC3**: Given 5 autonomous merges in the window, when `check-merge-policy.sh` runs on an otherwise passing PR, then `daily_cap` is `ok:false` and the result is `escalate`. Given 4, then it is `ok:true`. A sixth merge attempt therefore escalates.
- **AC4**: Given `GATE_MODE_MERGE=agent`, the policy passes and the gatekeeper answers `approve` for the current head SHA, when the gate-merge workflow runs on a `claude/*` PR, then it squash-merges with `sha=<approved head>`, then adds the `gate:auto` label and posts one "Gate decision (agent)" comment (policy table, reasons, head SHA).
- **AC5**: Given a push after the decision, so the PR head differs from the approved SHA, when the merge call runs, then GitHub rejects it (409), nothing is merged, and the workflow escalates with `needs-human` and a comment. The merge call always passes the SHA explicitly.
- **AC6**: Given a PR touches any path under `.github/`, `.claude/`, `infra/`, `config/`, `deploy/`, `CLAUDE.md`, `AGENTS.md` or `CODEOWNERS`, or has the `security` label, when the gate runs in `agent` mode, then it merges nothing and escalates, whatever the gatekeeper answers (the gatekeeper is not even called). Enforced through `check-merge-policy.sh` (`human_owned_paths`, `blocking_labels`).
- **AC7**: Given policy failure, gatekeeper `escalate`, malformed output, or an `approve` for another SHA, when the workflow runs in `agent` mode, then it merges nothing, adds `needs-human` to the PR, and posts one comment with the policy table. Given `request-changes`, it posts one comment that starts with `@claude` and lists reasons; after two such comments it adds `needs-human` instead.
- **AC8**: Given `GATE_MODE_MERGE` resolves to `human` or `shadow` (including unset and invalid values), when the workflow runs, then no merge call, label, approval or `@claude` comment is made. Acting requires the exact value `agent`.
- **AC9**: Given a release-please PR (branch `release-please--*`), when mode is `agent`, then it merges only if the commits since the last release include a `feat` or `fix`; otherwise it escalates. It still escalates on the human-owned-path rule where it applies.
- **AC10**: Given the workflow file, then the gatekeeper token is created only in the job that merges and labels; the agent job has a read-only token and no OIDC; and no PR code is checked out (base branch only).
- **AC11**: Given mode `human` or unset, `./mvnw verify` and the existing shadow behaviour are unchanged.
- **AC12**: Given Terraform with the effective merge mode `agent`, then the ruleset `bypass_actors` includes the gatekeeper app for pull requests only; in any other mode it does not.

## Design

The implementer agent may only write under `tools/`. Human-owned paths are done by the maintainer in their own PRs.

- **Agent may write** (`tools/gates/`):
  - `gather-facts.sh` and `gather-spec-facts.sh`: replace the hard-coded `0` with a shared helper (`count-autonomous-merges.sh`). It does read-only `gh api` GETs of closed PRs on `main` sorted by update time, with `per_page=100`, filters `merged_at` in the last 24 hours and `merged_by.login == taskflow-gatekeeper[bot]`, and fails closed on any error or a full last page. Because a PR list does not carry `merged_by`, the helper reads it from each candidate PR (`GET pulls/{n}`); the candidate set is bounded by the page limit.
  - `merge-approved.sh <owner/repo> <pr> <approved-sha>`: the only write step. It calls `PUT pulls/{n}/merge` with `merge_method=squash` and `sha`, refuses to run unless `GATE_MODE_MERGE` is exactly `agent`, and maps 409 to a clear non-zero exit. `decide-merge.sh` maps policy result plus gatekeeper output to one action (`merge`, `request-changes`, `escalate`), including the release-please rule.
  - Tests: `test-count-autonomous-merges.sh`, extended `test-check-merge-policy.sh`, `test-gather-facts.sh`, `test-gather-spec-facts.sh`, `test-merge-approved.sh`, `test-decide-merge.sh`, all with stubbed `gh` and canned JSON, same style as the existing tests.
- **Maintainer implements**:
  - `.github/workflows/gate-merge.yml`: add an `act` job (gatekeeper App token from `GATEKEEPER_PRIVATE_KEY`) that runs only when mode is `agent`, calling the scripts above; extend `tools/gates/test-gate-merge-readonly.sh` so write verbs are allowed only in that job and only behind the `agent` condition.
  - `infra/modules/github/main.tf`: a conditional `bypass_actors` entry (`pull_request` mode only) when the merge mode is `agent`.
  - Release-please `feat`/`fix` rule input, if it needs a workflow step.
- No Java, DTO, Flyway or UI change. Hooks and deny rules stay unchanged.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1, AC2 | Bash test with stubbed `gh` (counts, API error, malformed, truncated page) | `tools/gates/test-count-autonomous-merges.sh`, `tools/gates/test-gather-facts.sh`, `tools/gates/test-gather-spec-facts.sh` |
| AC3 | Bash table test with fixtures (4 passes, 5 and 6 escalate) | `tools/gates/test-check-merge-policy.sh` |
| AC4, AC5 | Bash test with stubbed `gh`: merge call carries `sha`, 409 handled; then a manual run on a real PR with mode `agent` | `tools/gates/test-merge-approved.sh`; manual, recorded in the maintainer PR |
| AC6 | Bash fixtures with carve-out paths and `security` label plus static check that the agent is not called on failure | `tools/gates/test-check-merge-policy.sh`, `tools/gates/test-decide-merge.sh` |
| AC7 | Bash table test of the decision mapping | `tools/gates/test-decide-merge.sh` |
| AC8 | Bash test: `human`, `shadow`, unset, `AGENT`, `true` never reach the merge call; static check of the workflow | `tools/gates/test-merge-approved.sh`, `tools/gates/test-gate-merge-readonly.sh` |
| AC9 | Bash table test with release-please commit fixtures | `tools/gates/test-decide-merge.sh` |
| AC10 | Static text check of token scope and checkout | `tools/gates/test-gate-merge-readonly.sh` |
| AC11 | CI green; diff review | PR checklist |
| AC12 | `terraform validate` and plan review in the maintainer PR | `infra/` (human-owned) |

## Out of scope

- Deploy gate (slice 5/5), circuit breaker (#78), spec gate changes, creating the App, changing the flag values, docs and ADR 0009.
- Merging PRs that touch human-owned paths or carry `security`, which always go to a person.
- Enforcing the cap with a stored counter; the cap is derived from merge history.

## Risks and open questions

- A merge by an agent removes the human check on code. Reviewer to confirm `agent` is allowed before shadow metrics (spec 016, AC9) show enough agreement.
- The count relies on `merged_by` being the app. A person using the app token, or a merge by another identity, is not counted. Reviewer to decide if counting `gate:auto` labelled merges as well is wanted.
- The window is rolling 24 hours, not a calendar day. Reviewer to confirm.
- Counting needs up to 100 extra reads per gate run; failing closed on a full page means a very busy repo escalates. Acceptable and the safe side.
- Precondition from the owner: no gate may be set to `agent` until AC1 to AC3 are implemented. #78 may take the counter instead; if so, this spec must be adjusted before approval.
- Terraform `bypass_actors` lets the app skip code-owner approval; the maintainer must apply it before the first `agent` run.
- Bash tests in CI are the only automation; the Maven gates do not cover this slice.
