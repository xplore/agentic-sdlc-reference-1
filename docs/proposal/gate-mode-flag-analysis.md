# Analysis: a flag that switches the three human gates to agent decisions

Status: analysis for a decision, nothing changed yet. Written 2026-12-23. Decisions 1–4 made 2026-12-24.

## 1. What is asked

A flag controls the three gates:

| Gate | Today (flag = true) | Flag = false |
|---|---|---|
| 1. Spec | A person reviews and merges the spec PR, then adds `agent:implement` | An agent reviews the spec, merges it and starts the implementer |
| 2. Merge | A person (code owner) merges a green code PR | An agent merges when the PR meets the merge policy |
| 3. Production | A person in `PROD_APPROVERS` dispatches the deploy and approves the `production` environment | An agent dispatches the deploy after staging passes, and production deploys without a person |

## 2. What stands in the way today (found in the repo and in today's runs)

| Blocker | Where | Why it matters |
|---|---|---|
| Ruleset needs a **code-owner approval** to merge | `infra/modules/github/main.tf` (`protect-main`) | No bot can be a code owner, so no agent can satisfy this. Only an actor on the ruleset's bypass list can merge without it. |
| Agents may never merge, approve or deploy | `.claude/hooks/guard-bash.sh` (lines 19–24), `.claude/settings.json` deny rules, `CLAUDE.md` golden rule 2 | This is right for the agents that *write* code, and should stay. The decider must be a different identity. |
| **Production environment reviewers** | Terraform `github_repository_environment.production` | GitHub refuses environment approvals from app tokens ("Resource not accessible by integration": seen today). With reviewers on, an agent can never pass Gate 3. |
| `deploy.yml` approver check | `.github/workflows/deploy.yml` "Gate: production approver" | Accepts only users in `PROD_APPROVERS`. |
| Workflows started by `GITHUB_TOKEN` don't trigger other workflows | GitHub platform rule (lesson 1.4) | Agent merges and label changes must use an app token, or the chain (release, deploy, implementer) stops. |
| Spec merge doesn't start the implementer | `agent-implement.yml` runs on the `agent:implement` label, which a person adds | Something must add the label after an autonomous spec merge. |
| Nothing dispatches production after staging | `release.yml` ends at staging | A new step must start the production deploy. |
| No automatic rollback | `deploy.yml` | Without a person watching, a failed production smoke test must roll back by itself. |

## 3. Recommended design

### 3.1 The flag

- **Three values, not two: `human` · `shadow` · `agent`**, held in a Terraform variable `gate_mode` and written to an Actions variable `GATE_MODE` (like `AGENTS_ENABLED` today).
  - `human`: today's behaviour (your "true").
  - `agent`: agents decide (your "false").
  - `shadow`: people still decide, but the gatekeeper agent posts the decision it *would* have made. This measures how often it agrees with people before anyone trusts it. Today's run is the argument: the AI reviewer called PR #35 "looks good" while it held a rate-limit bypass. In `agent` mode that would have shipped.
- Optional per-gate overrides (`GATE_MODE_SPEC`, `GATE_MODE_MERGE`, `GATE_MODE_DEPLOY`) so you can automate Gate 1 long before Gate 3.
- **Changing the flag is always a human action.** It lives in `infra/`, which is human-owned and code-owner protected in every mode. An agent can never turn its own autonomy on.

### 3.2 A separate decider identity: the gatekeeper

- **A new GitHub App, "taskflow-gatekeeper"**, separate from the Claude app that writes code. Separation of duties: the identity that writes a change never approves it.
  - Permissions: contents, pull requests and issues (write); actions (write, to dispatch deploys); deployments (write). Nothing else.
  - Its token comes from `actions/create-github-app-token` with the app ID and private key in Actions secrets. You create the app once in GitHub settings (apps can't be created by Terraform). It's free.
- **A new agent definition, `.claude/agents/gatekeeper.md`**, with read-only tools (Read, Grep, Glob, `gh pr view/diff`, `gh issue view`). It returns a structured decision: `approve`, `request-changes` or `escalate`, with reasons for each policy item.
- **The workflow performs the merge or dispatch, never the agent.** The agent has no merge or deploy tool, so the hooks and deny rules stay exactly as they are for every agent.

### 3.3 Deterministic preconditions before the agent is asked

A script (`tools/gates/check-merge-policy.sh`) checks facts first. If any fails, the gate escalates to a person, and the agent is not consulted:

- every required check is green on the current head;
- the review agent posted a verdict on the current head, with no blocking items;
- the PR links an issue and an approved spec, and touches fewer than 400 lines;
- the CI fixer used fewer than 3 attempts;
- no `security`, `needs-human` or `governance` label;
- **no changes under human-owned paths**: `.github/`, `.claude/`, `infra/`, `config/`, `deploy/`, `CLAUDE.md`, `AGENTS.md`, `CODEOWNERS`;
- no Flyway migration that drops or renames a column or table (additive migrations are allowed);
- the daily cap isn't reached (for example 5 autonomous merges and 2 autonomous production deploys a day).

### 3.4 Gate by gate

**Gate 1, spec:**
- New `gate-spec.yml` runs when the review of a spec PR (`claude/*-spec-*`) finishes.
- In `agent` mode, the gatekeeper checks the spec against the issue and the template: testable criteria, a test plan whose test names actually run (`*Test` / `*IntegrationTest`), and settled open questions. Then the workflow merges with the gatekeeper token and adds `agent:implement`.
- In `human` mode, nothing changes. A useful extra in every mode: add `agent:implement` automatically when a person merges a spec PR.

**Gate 2, merge:**
- New `gate-merge.yml` runs on `workflow_run` completion of CI, Security and Agent review for `claude/*` PRs.
- In `agent` mode: preconditions, then the gatekeeper decision, then a squash merge with the gatekeeper token, or an `@claude` change request, or the `needs-human` label.
- Terraform adds the gatekeeper app to the ruleset's `bypass_actors` (mode `pull_request`) **only when the mode is `agent`**. Direct pushes stay impossible for everyone.
- Release PRs: the gatekeeper merges a release-please PR only when it contains a `feat` or `fix`, which avoids a production deploy for docs alone.

**Gate 3, production:**
- `release.yml` (or a new `gate-deploy.yml` on its completion), in `agent` mode after a green staging smoke test:
  - the gatekeeper checks the smoke result, new Sentry errors on staging, the change list and the daily cap;
  - it then dispatches `deploy.yml` for production with the gatekeeper token.
- `deploy.yml` accepts the gatekeeper app as the actor only when `GATE_MODE_DEPLOY=agent`.
- Terraform adds the `production` environment's required reviewers **only in `human` and `shadow` mode**, because an app can never approve them.
- **New: automatic rollback.** If the production smoke test fails, redeploy the previous signed digest, open an incident issue, and switch on the circuit breaker below.

**Not part of the flag (stays human in every mode):**
- Terraform applies (the `infrastructure` environment keeps its reviewers);
- changes to the flag itself;
- the kill switch `AGENTS_ENABLED`;
- everything under the human-owned paths listed in 3.3.

### 3.5 Safety nets for `agent` mode

- **Circuit breaker:** a production rollback, a red `main` after an autonomous merge, or two reverts in 7 days opens an `autonomy-paused` issue. Every gate workflow checks for that issue and falls back to human mode until a person closes it.
- **Audit trail:** every autonomous decision posts a "Gate decision" comment (the policy checklist, the agent's reasons, the commit SHA) and adds a `gate:auto` label. The metrics report gains "autonomous vs human decisions", "agreement in shadow mode" and "rework after autonomous merge".
- **Kill switches:** `AGENTS_ENABLED=false` stops everything, and `GATE_MODE=human` restores people at the gates. Both are one variable.

## 4. Change list

| Area | Files | Change |
|---|---|---|
| Flag | `infra/variables.tf`, `infra/main.tf`, `infra/modules/github/{main,variables}.tf` | `gate_mode` (+ per-gate overrides) → Actions variables. Ruleset `bypass_actors` for the gatekeeper app and production reviewers, each conditional on the mode. Gatekeeper app ID as a variable. |
| Identity | GitHub UI (once), Actions secrets | Create the gatekeeper app; store its app ID and private key. |
| Agent | `.claude/agents/gatekeeper.md` (new) | Read-only decider with a structured output and the policy. |
| Policy | `tools/gates/check-merge-policy.sh` (new) + tests | Deterministic preconditions (3.3). |
| Workflows | `gate-spec.yml`, `gate-merge.yml`, `gate-deploy.yml` (new); `deploy.yml`, `release.yml` | Gate logic per mode, app-token merges and dispatch, accepting the gatekeeper actor, automatic rollback. |
| Guardrails | `.claude/hooks/test-hooks.sh` | No rule is loosened. Add tests that prove authoring agents still can't merge, approve or deploy in any mode. |
| Metrics | `agent-metrics.yml` | Autonomous decisions, shadow agreement, rework after autonomous merge. |
| Docs | `CLAUDE.md`, `AGENTS.md`, `docs/guides/{governance,agent-playbook,ecosystem-overview,developer-guide,rollout-guide,lessons-learned,recreate-setup-spec}.md`, `docs/adr/0009-gate-modes.md` (new), diagrams `02-change-lifecycle`, `04-agent-guardrails`, README, Word copies, the LinkedIn kit (concept 1) | Describe the modes, carve-outs and rollout. |
| This session | The hourly check-in scheduled task | Not needed in `agent` mode. Delete it when switching. |

Rough size: about 3 new workflows, 1 agent, 1 script with tests, around 6 Terraform resources touched, 2 workflows changed, plus the docs. Work on it as one spec per gate, Gate 1 first.

## 5. Suggested rollout

1. Build everything with `GATE_MODE=human` (no behaviour change), then switch to `shadow` for a few weeks.
2. Move Gate 1 to `agent` once shadow agreement on specs is high. Specs are cheap to correct.
3. Move Gate 2 next, with the carve-outs and caps.
4. Move Gate 3 last, only after automatic rollback has been proven on staging.

## 6. Decisions

1. **Decided (2026-12-24): three values**, `human` / `shadow` / `agent`.


2. **Decided: one flag (`GATE_MODE`) plus optional per-gate overrides** (`GATE_MODE_SPEC`, `GATE_MODE_MERGE`, `GATE_MODE_DEPLOY`).
3. **Decided: the carve-outs stay human in every mode**: guardrail and infra paths, the `security` label, destructive migrations, Terraform applies and the flag itself.
4. **Decided: daily caps in `agent` mode** of 5 autonomous merges and 2 autonomous production deploys.
5. Open: the owner creates the gatekeeper GitHub App (settings in the PR conversation).
