# Agents

All agents are Claude Code, configured in `.claude/agents/*.md` and run by
`.github/workflows/agent-*.yml` (or interactively on a laptop). They share `CLAUDE.md`.

| Agent | Triggered by | Does | May NOT |
|---|---|---|---|
| `triage` | issue opened | labels type/size, finds duplicates, asks clarifying questions | write code, close issues |
| `spec-writer` | label `agent:spec` | writes `specs/NNN-*.md` and opens a spec PR | touch `app/`, `web/` |
| `implementer` | label `agent:implement`, added when the spec merges | implements the spec with tests, opens a PR | merge, push to `main`, edit guardrail paths |
| `test-engineer` | every PR (via reviewer) | checks acceptance-criteria coverage, suggests missing tests | change production code |
| `reviewer` | PR opened/updated | inline review against `CLAUDE.md`, ADRs and the spec | approve or merge |
| `security-reviewer` | PR touching auth, deps, `infra/`, workflows, or label `security` | threat-models the diff | dismiss scanner findings |
| `docs-writer` | PR merged to `main` | opens a docs PR if behaviour changed | change code |
| `release-manager` | release PR updated | writes human-readable release notes | deploy |
| `ci-fixer` | CI failed on a `claude/*` branch | fixes the build, max 3 attempts | skip or weaken checks |
| `ops-investigator` | daily schedule, or run by hand with a question | turns failed checks, bad health and Sentry errors into reproducible bug issues | restart, roll back, change infra |
| `gatekeeper` | a gate in `shadow` or `agent` mode (all are `human` now) | answers approve, request changes or escalate for one commit | merge or deploy: a script acts on its answer |

## Human gates

1. **Spec approval**: a person merges the spec PR.
2. **Code approval**: CODEOWNER review and all required checks green before merge.
3. **Production approval**: only `PROD_APPROVERS` can run the production deploy.

## Guardrails (defence in depth)

| Layer | Control |
|---|---|
| Prompt | Role-specific instructions in `.claude/agents/`, shared rules in `CLAUDE.md` |
| Tools | Per-agent tool allow-list; `.claude/settings.json` deny rules |
| Hooks | `.claude/hooks/`: block guardrail-path edits, secrets in files, pushes to `main`, merges, `terraform apply` |
| Tokens | Workflow `permissions:` are minimal per job; agents get no deploy or cloud secrets |
| Platform | CODEOWNERS, required checks and rulesets (public), compensating controls (private) |
| People | The three human gates above |
| Kill switch | Repo variable `AGENTS_ENABLED=false` stops every agent workflow on its next trigger, but not the deploy gate (see the [kill switch runbook](docs/runbooks/agents-kill-switch.md)) |

## Escalation

An agent that can't proceed **stops, explains in a comment, and adds `needs-human`**.
It never works around a guardrail.
