# Rolling this out in an organisation

Adopt in phases. Move to the next phase only when the current one's exit criteria hold for a
few weeks. Measure with [metrics.md](metrics.md).

## Phase 0: foundations (no agents yet)

- `CLAUDE.md` with the real rules of the codebase; ADRs for the big decisions.
- Deterministic gates in CI that you trust: build, tests, coverage, static analysis, security
  scans. Agents are only as safe as these gates.
- Conventional Commits, small PRs, CODEOWNERS.

**Exit:** CI catches the defects you care about; main is green most of the time.

## Phase 1: AI review only

- Turn on `agent-review` (and `agent-triage`). Agents comment; they never write code.
- People keep doing all the implementation.

**Exit:** reviewers find the AI review useful (ask them), with few false alarms.

## Phase 2: spec and implement on low-risk work

- Turn on `agent-spec`, `agent-implement`, `agent-ci-fixer`, `agent-docs`.
- Start with well-bounded issues: small features, bug fixes with a reproduction, test gaps,
  documentation.
- Every spec and every PR still gets a human review.

**Exit:** merge rate above 70%, no rise in escaped defects, review time stable.

## Phase 3: wider autonomy

- Larger features split into several specs; the release-manager and ops agents.
- Agents on more repositories, each with its own `CLAUDE.md` and gates.
- Keep the three human gates. Autonomy grows in what agents *prepare*, not in what they
  *decide*.

## Roles

| Role | Responsibility |
|---|---|
| Engineering lead | Owns `CLAUDE.md`, ADRs and the gates; decides the phase |
| Maintainers / CODEOWNERS | Gates 1 and 2: spec and PR review |
| Release approvers | Gate 3: production deploys |
| Platform / DevEx | Agent definitions, workflows, hooks, metrics |
| Security | Guardrail review, token policy, scanner configuration |

## Common pitfalls

- Vague issues: the agent builds the wrong thing quickly. Invest in specs.
- Weak tests: the agent "passes" CI with wrong behaviour. Fix the gates first.
- Rubber-stamp reviews: a person merging without reading is the biggest risk in the system.
- Too much at once: one repository, one team, one phase at a time.
