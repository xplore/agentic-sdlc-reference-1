# Agentic SDLC Reference Platform

A working reference for an **AI-agent-driven software development lifecycle**. Claude Code agents plan, build, test, review, document and release a sample app, while humans approve the spec, the merge and the production deploy.

> **Status:** live. Staging and production run on Render's free tier, and the agents have built the demo backlog
> through the three gates. To make your own copy, start with the [recreate spec](docs/guides/recreate-setup-spec.md)
> and [accounts and setup](docs/guides/accounts.md). The original plan is in
> [docs/proposal/PROPOSAL-agentic-sdlc.md](docs/proposal/PROPOSAL-agentic-sdlc.md); Word copies of every document are in [docs/word/](docs/word/).

![Ecosystem overview](docs/architecture/rendered/01-ecosystem-overview.svg)

## How it works

1. **Plan:** open an issue. The triage agent labels it; `agent:spec` gets a spec PR. **You merge the spec.**
2. **Build:** merging the spec adds `agent:implement` (without the gatekeeper app, you add it), and the implementer agent opens a tested pull request.
3. **Verify:** CI runs every gate; the reviewer agent reviews; the CI-fixer repairs failures. **You merge.**
4. **Release:** merging the release PR builds, signs and deploys to staging. **You deploy to production.**
5. **Operate:** Sentry and OpenTelemetry watch; the ops agent files issues; a weekly report measures it all.

Read the [ecosystem overview](docs/guides/ecosystem-overview.md) for the full picture.

## Quick start

Prerequisites: JDK 21 and Docker. Maven and Node are downloaded automatically.

```bash
make verify   # ./mvnw verify: build UI + API, run every quality gate
make up       # build the image, start app + Postgres at http://localhost:8080
make e2e      # Playwright browser tests against the running stack
make down     # stop everything
```

Run `make help` to list all targets.

- UI: http://localhost:8080
- API docs: http://localhost:8080/swagger-ui.html
- Health: http://localhost:8080/actuator/health

## Repository map

| Path | What |
|---|---|
| `app/` | Spring Boot API (Java 21): domain, application, persistence, web layers |
| `web/` | React + TypeScript UI, built by Maven and served by the app |
| `e2e/` | Playwright for Java browser tests |
| `specs/` | One spec per change: the contract agents build against |
| `CLAUDE.md`, `AGENTS.md` | Rules for every agent, and the agent roster |
| `.claude/` | Agent definitions, permission rules, guardrail hooks (with tests), skills |
| `.github/workflows/` | CI, security, release, deploy, IaC, guard-main, metrics and `agent-*` workflows |
| `infra/` | Terraform: GitHub governance, Render hosting, Sentry |
| `deploy/` | Dockerfile, local compose stack, Render deploy and smoke-test scripts |
| `tools/` | Docs (diagrams, Word), metrics, ops and gate scripts |
| `docs/` | Guides, runbooks, ADRs, diagrams, proposal, Word copies, LinkedIn post |

## Documentation

| Read this | To |
|---|---|
| [Ecosystem overview](docs/guides/ecosystem-overview.md) | Understand the whole system, with diagrams |
| [Accounts and setup](docs/guides/accounts.md) | Create the free accounts and tokens, run `make bootstrap` |
| [Developer guide](docs/guides/developer-guide.md) | Work day to day with the agents |
| [Agent playbook](docs/guides/agent-playbook.md) | Understand, tune or add an agent |
| [Governance and security](docs/guides/governance.md) | Review the controls, gates and risks |
| [IaC guide](docs/guides/iac-guide.md) | Change infrastructure safely |
| [Observability](docs/guides/observability.md) and [Metrics](docs/guides/metrics.md) | Watch the app and measure the agents |
| [JVM memory](docs/guides/jvm-memory.md) and [Cold start](docs/guides/cold-start.md) | Fit the app in 512 MB and wake it quickly |
| [Gate mode analysis](docs/proposal/gate-mode-flag-analysis.md) | See how an agent could hold the gates (all are `human` today) |
| [Rollout guide](docs/guides/rollout-guide.md) | Adopt this in an organisation, in phases |
| [Demo script](docs/guides/demo-script.md) | Walk through a demo, using issues #2 to #8 as examples |
| [Lessons learned](docs/guides/lessons-learned.md) | Anticipate and avoid the problems we hit building and deploying this |
| [Recreate-the-setup spec](docs/guides/recreate-setup-spec.md) | Give it to a Claude agent to rebuild this setup with those problems designed out |
| [Runbooks](docs/runbooks/) | Deploy, roll back, handle incidents, rotate tokens, stop the agents, rebuild |
| [ADRs](docs/adr/README.md) | See why it is built this way |
| [Handbook (Word)](docs/word/TaskFlow-Agentic-SDLC-Handbook.docx) | Read all of the above as one document |

## Docs tooling

```bash
tools/docs/render-diagrams.sh   # docs/architecture/*.mmd → rendered/*.svg + *.png
tools/docs/build-word.sh        # docs/**/*.md → docs/word/*.docx, plus the combined handbook
```

Both use a local Chrome or Chromium; set `CHROME_PATH` to point at one.
