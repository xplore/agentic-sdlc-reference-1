# Proposal: Agentic SDLC Reference Platform

| | |
|---|---|
| **Status** | v3: all decisions made, build started |
| **Date** | 2026-12-21 |
| **Repo** | `agentic-sdlc-reference-1`, **private** until it's demo-ready, then made public |
| **Decided** | Java backend + React UI · Maven · GitHub Free · private repo · Claude subscription (no API key) · Render free tier · Terraform IaC with HCP Terraform state |

**Changes since v2:** colour-coded diagrams (§5), Word copies of all docs, and a LinkedIn post (§9). the UI is React + TypeScript, built by Maven and served by the Spring Boot app as one deployable (§3). GitHub Free on a private repo can't enforce some gates, so §6 adds compensating controls until the repo goes public. Open questions are resolved (§14).

---

## 1. Goal

Build a working, opinionated reference repository that shows how a software team runs an **agent-driven SDLC**: AI agents do most of the planning, coding, testing, reviewing, documenting and releasing, while **humans stay in charge of intent, approvals and production**.

The repo has two layers:

1. **The ecosystem** (the real product): agent definitions, guardrails, CI/CD pipelines, quality and security gates, release automation, infrastructure as code, observability, and docs.
2. **A small sample application** that the ecosystem builds and ships. Its only job is to give the agents realistic work.

Success criteria:

- A GitHub Issue → an agent writes a spec → a human approves it → an agent opens a PR with code and tests → automated gates and AI review run → a human merges → the change deploys to staging automatically and to production after a human approval.
- Every step is reproducible, auditable and bounded by guardrails.
- **$0 in platform cost.** The agents run on your existing Claude subscription.

---

## 2. Guiding principles (the "best practices" this demonstrates)

| # | Principle | How it shows up in the repo |
|---|---|---|
| P1 | **Humans own intent and risk; agents own toil** | Three mandatory human gates: spec approval, PR merge, production deploy |
| P2 | **Spec-driven development** | Every change starts as an issue → written spec (`specs/NNN-*.md`) with acceptance criteria before code |
| P3 | **Agents are least-privilege, role-scoped** | Each agent has its own tool allow-list, file scope and token permissions |
| P4 | **Context as code** | `CLAUDE.md`, ADRs, coding standards and agent definitions are versioned and reviewed like code |
| P5 | **Deterministic gates beat LLM opinions** | Build, tests, coverage, static analysis, architecture rules and security scans are hard blockers. AI review is advisory |
| P6 | **Shift-left security and supply chain** | SBOM, signed images, pinned actions, short-lived OIDC credentials instead of long-lived secrets, Dependabot |
| P7 | **Small batches, trunk-based** | Short-lived branches, conventional commits, automated changelog and semantic versioning |
| P8 | **Infrastructure as code** | Repo governance and hosting are declared in Terraform and the Render Blueprint, never clicked by hand |
| P9 | **Everything observable, including the agents** | App telemetry (OpenTelemetry) plus agent run logs and outcome metrics |
| P10 | **Fail safe** | Agents can never push to `main`, merge, deploy to prod or read deploy secrets. One repo variable is the kill switch |
| P11 | **Docs-as-code** | Diagrams, ADRs and runbooks live in the repo and publish to a docs site |

---

## 3. Sample application: "TaskFlow" (Java backend, React UI)

A minimal team task-tracker. All backend code is Java, so you and your team can read and judge every line of business logic the agents produce.

| Layer | Choice | Why |
|---|---|---|
| Language/runtime | **Java 21 (LTS)** | Current LTS: records, pattern matching, virtual threads |
| Framework | **Spring Boot 3.x** (Web, Data JPA, Validation, Actuator) | Industry standard; agents are very fluent in it |
| UI | **React 18 + TypeScript (Vite)** in a `web/` Maven module | Modern SPA. Maven builds it (frontend-maven-plugin) and Spring Boot serves it, giving **one JAR and one Docker image** on Render |
| UI quality | ESLint, Prettier, `tsc`, Vitest + React Testing Library | Same gate model as the Java side, run inside `./mvnw verify` |
| Build | **Maven** (with Maven Wrapper), multi-module | Familiar to most Java teams; Gradle is possible if you prefer it |
| Database | PostgreSQL 16 + **Flyway** migrations | Realistic; free locally and on Render |
| API contract | OpenAPI 3 via springdoc | Gives agents and humans a machine-readable API |
| Packaging | Docker image (Eclipse Temurin JRE, non-root) | Same artifact from laptop to prod |
| Local dev | `docker compose`, Dev Container, `./mvnw` targets | One-command onboarding |

**Java quality toolchain** (all run with `./mvnw verify`):

| Concern | Tool |
|---|---|
| Unit tests | JUnit 5, AssertJ, Mockito |
| Integration tests | **Testcontainers** (real Postgres in Docker) |
| End-to-end UI tests | **Playwright for Java** |
| Coverage gate | JaCoCo (≥ 80% line coverage) |
| Formatting | Spotless (google-java-format) |
| Static analysis | Checkstyle, SpotBugs + FindSecBugs, Error Prone |
| Architecture rules | **ArchUnit** (e.g. "controllers must not call repositories directly"); very effective at keeping agent-written code inside the intended design |
| Mutation testing (nightly) | PIT, which measures whether the agent-written tests actually catch bugs |

**What isn't Java, and why:** the React UI (TypeScript), CI workflows (YAML), Terraform (HCL), and a few short shell hooks. Everything builds and tests through Maven, so `./mvnw verify` is the one command to know. Some CLI tools, such as the docs-site generator and Semgrep, happen to be written in Python; they run as tools only, and there is no Python code in the repo.

**Seeded backlog:** I'll pre-create about 6 GitHub Issues (e.g. "add due dates", "add tags", "rate-limit the API", "audit log") for the agents to implement end to end in the demo.

---

## 4. The agent roster

All agents run on **Claude Code**: interactively on a developer's laptop, and headless in GitHub Actions through the official `anthropics/claude-code-action`. Each is a versioned file in `.claude/agents/` with its own prompt, tools and permissions.

| Agent | Trigger | Does | Can NOT |
|---|---|---|---|
| **Triage** | New issue | Labels, de-duplicates, asks clarifying questions, sizes the work | Write code |
| **Spec / Planner** | Label `agent:spec` | Writes `specs/NNN-*.md`: problem, acceptance criteria, design, test plan, risks. Opens a spec PR | Touch `src/` |
| **Implementer** | Spec merged, or `@claude implement` | Writes code and tests on a feature branch, opens a linked PR | Merge, push to `main`, edit CI, IaC or agent configs |
| **Test engineer** | PR opened | Fills test gaps, maps tests to acceptance criteria, reads PIT mutation results | Change production code |
| **Reviewer** | PR opened/updated | Inline review against `CLAUDE.md`, ADRs and ArchUnit rules | Approve (its review is advisory) |
| **Security reviewer** | PR touches auth, deps, `infra/`, or label `security` | Threat-models the diff, explains scanner findings, proposes fixes | Dismiss scanner alerts |
| **Docs** | PR merged | Updates docs, diagrams and changelog notes | Change code |
| **Release manager** | Push to `main` | Maintains the release PR (version bump, changelog), drafts notes | Deploy to prod |
| **CI fixer** | CI fails on an agent PR | Reads logs and pushes a fix (max 3 attempts, then hands off to a human) | Disable or skip checks |
| **Ops / Incident** | Alert or `@claude investigate` | Summarizes errors and traces, opens a bug with reproduction steps | Restart, roll back, or change infra |

**Human gates (non-negotiable):** (1) a human merges the spec PR. (2) CODEOWNERS approval plus all checks green. (3) the production deploy needs a required reviewer on the GitHub Environment.

**IaC changes** (`infra/`) are always written by a human, or by the Implementer only when a human asks interactively. They always need CODEOWNER review, and `terraform plan` output is posted on the PR before any apply.

---

## 5. Architecture diagrams

All diagrams share one colour key, so a colour always means the same thing:

| Colour | Meaning |
|---|---|
| 🟨 Amber | Humans and the three human approval gates |
| 🟪 Purple | AI agents (Claude Code) |
| ⬜ Slate | GitHub platform (issues, PRs, Actions, registry) |
| 🟩 Green | Deterministic quality gates (build, tests, architecture rules) |
| 🩷 Pink | Security and supply chain (scans, SBOM, signing) |
| 🟦 Teal | Infrastructure as code (Terraform) |
| 🔵 Blue | Runtime and hosting (staging, production) |
| 🟥 Red | Observability, or a blocked change |

```mermaid
%%{init: {'theme':'base','themeVariables':{'fontFamily':'Arial','fontSize':'15px'}}}%%
flowchart LR
  classDef human fill:#FEF3C7,stroke:#D97706,stroke-width:2px,color:#78350F
  classDef agent fill:#EDE9FE,stroke:#7C3AED,stroke-width:2px,color:#4C1D95
  classDef github fill:#F1F5F9,stroke:#475569,stroke-width:2px,color:#0F172A
  classDef gate fill:#DCFCE7,stroke:#16A34A,stroke-width:2px,color:#14532D
  classDef sec fill:#FCE7F3,stroke:#DB2777,stroke-width:2px,color:#831843
  classDef iac fill:#CCFBF1,stroke:#0D9488,stroke-width:2px,color:#134E4A
  classDef runtime fill:#DBEAFE,stroke:#2563EB,stroke-width:2px,color:#1E3A8A
  classDef obs fill:#FEE2E2,stroke:#DC2626,stroke-width:2px,color:#7F1D1D
  H[Humans & approval gates]:::human ~~~ A[AI agents]:::agent ~~~ G[GitHub platform]:::github ~~~ Q[Quality gates]:::gate
  S[Security & supply chain]:::sec ~~~ I[Infrastructure as code]:::iac ~~~ R[Runtime / hosting]:::runtime ~~~ O[Observability / blocked]:::obs
```

### 5.1 Ecosystem overview: five stages, three human gates

```mermaid
%%{init: {'theme':'base','themeVariables':{'fontFamily':'Arial','fontSize':'15px','lineColor':'#475569'}}}%%
flowchart TB
  classDef human fill:#FEF3C7,stroke:#D97706,stroke-width:3px,color:#78350F
  classDef agent fill:#EDE9FE,stroke:#7C3AED,stroke-width:2px,color:#4C1D95
  classDef github fill:#F1F5F9,stroke:#475569,stroke-width:2px,color:#0F172A
  classDef gate fill:#DCFCE7,stroke:#16A34A,stroke-width:2px,color:#14532D
  classDef sec fill:#FCE7F3,stroke:#DB2777,stroke-width:2px,color:#831843
  classDef iac fill:#CCFBF1,stroke:#0D9488,stroke-width:2px,color:#134E4A
  classDef runtime fill:#DBEAFE,stroke:#2563EB,stroke-width:2px,color:#1E3A8A
  classDef obs fill:#FEE2E2,stroke:#DC2626,stroke-width:2px,color:#7F1D1D

  subgraph S1["1 · PLAN"]
    direction LR
    ISS[GitHub Issue]:::github --> TRI[Triage agent]:::agent --> SPEC[Spec agent<br/>writes spec + tests plan]:::agent --> G1{{GATE 1<br/>approve spec}}:::human
  end
  subgraph S2["2 · BUILD"]
    direction LR
    IMPL[Implementer agent<br/>Java + React code & tests]:::agent --> PR[Pull request]:::github
  end
  subgraph S3["3 · VERIFY"]
    direction LR
    CI[Quality gates<br/>./mvnw verify]:::gate --> SEC[Security gates<br/>scans, SBOM]:::sec --> REV[Test · Review ·<br/>Security agents]:::agent --> G2{{GATE 2<br/>approve & merge}}:::human
  end
  subgraph S4["4 · RELEASE"]
    direction LR
    REL[Release agent<br/>version + notes]:::agent --> IMG[Signed image]:::sec --> STG[Staging]:::runtime --> G3{{GATE 3<br/>approve prod}}:::human --> PROD[Production]:::runtime
  end
  subgraph S5["5 · OPERATE"]
    direction LR
    OBS[Sentry +<br/>OpenTelemetry]:::obs --> OPS[Ops agent files a new issue<br/>loops back to 1 · PLAN]:::agent
  end

  S1 --> S2 --> S3 --> S4 --> S5
  S5 ~~~ F

  subgraph F["FOUNDATIONS (apply to every stage)"]
    direction LR
    F1[Context as code<br/>CLAUDE.md · ADRs · specs]:::github ~~~ F2[Guardrails<br/>permissions · hooks · kill switch]:::agent ~~~ F3[Terraform IaC<br/>GitHub · Render · Sentry]:::iac ~~~ F4[GitHub<br/>system of record & audit]:::github
  end

  style S1 fill:#FAFAFF,stroke:#7C3AED
  style S2 fill:#FAFAFF,stroke:#7C3AED
  style S3 fill:#F7FEF9,stroke:#16A34A
  style S4 fill:#F5F9FF,stroke:#2563EB
  style S5 fill:#FFF8F8,stroke:#DC2626
  style F fill:#F8FAFC,stroke:#475569,stroke-dasharray:4 3
```

_Source: [`docs/architecture/01-ecosystem-overview.mmd`](../architecture/01-ecosystem-overview.mmd)_

### 5.2 Lifecycle of one change (issue → production)

```mermaid
%%{init: {'theme':'base','themeVariables':{'fontFamily':'Arial','fontSize':'15px','actorBkg':'#F1F5F9','actorBorder':'#475569','signalColor':'#334155','noteBkgColor':'#FEF3C7','noteBorderColor':'#D97706'}}}%%
%% layout: landscape
sequenceDiagram
  autonumber
  box rgb(254,243,199) Humans
    actor PM
    actor Lead as Tech lead
  end
  box rgb(241,245,249) GitHub
    participant GH as GitHub
  end
  box rgb(237,233,254) Agents
    participant Spec as Spec agent
    participant Impl as Implementer
    participant Rev as Review / Security
    participant Rel as Release agent
  end
  box rgb(220,252,231) Gates
    participant CI as CI gates
  end
  box rgb(219,234,254) Runtime
    participant Env as Staging / Prod
  end

  PM->>GH: Open issue "Add due dates"
  GH->>Spec: label agent:spec
  Spec->>GH: Spec PR (acceptance criteria, design, tests)
  rect rgb(254,243,199)
    Lead->>GH: GATE 1: review + merge spec
  end
  GH->>Impl: spec merged
  Impl->>GH: Feature PR (Java + React code, tests)
  GH->>CI: ./mvnw verify + security scans
  GH->>Rev: AI review (advisory only)
  CI-->>Impl: failure → CI-fixer loop (max 3 tries)
  rect rgb(254,243,199)
    Lead->>GH: GATE 2: approve + merge
  end
  GH->>Rel: push to main → release PR
  GH->>Env: build, sign, deploy staging, smoke test
  rect rgb(254,243,199)
    Lead->>Env: GATE 3: approve production
  end
  Env-->>GH: deploy status + release notes
```

_Source: [`docs/architecture/02-change-lifecycle.mmd`](../architecture/02-change-lifecycle.mmd)_

### 5.3 CI/CD pipeline

```mermaid
%%{init: {'theme':'base','themeVariables':{'fontFamily':'Arial','fontSize':'15px','lineColor':'#475569'}}}%%
%% layout: landscape
flowchart LR
  classDef human fill:#FEF3C7,stroke:#D97706,stroke-width:3px,color:#78350F
  classDef github fill:#F1F5F9,stroke:#475569,stroke-width:2px,color:#0F172A
  classDef gate fill:#DCFCE7,stroke:#16A34A,stroke-width:2px,color:#14532D
  classDef sec fill:#FCE7F3,stroke:#DB2777,stroke-width:2px,color:#831843
  classDef iac fill:#CCFBF1,stroke:#0D9488,stroke-width:2px,color:#134E4A
  classDef runtime fill:#DBEAFE,stroke:#2563EB,stroke-width:2px,color:#1E3A8A
  classDef block fill:#FEE2E2,stroke:#DC2626,stroke-width:2px,color:#7F1D1D

  A[PR opened]:::github --> B[Pre-checks<br/>title · template · size]:::github
  subgraph PRC["Pull-request checks (run in parallel)"]
    direction TB
    C1[Java build<br/>format · static analysis<br/>JUnit · ArchUnit · JaCoCo]:::gate
    C2[Integration & UI<br/>Testcontainers · Vitest<br/>Playwright E2E]:::gate
    C3[Security<br/>Semgrep · Gitleaks<br/>OSV · Trivy image]:::sec
    C4[IaC if infra/ changed<br/>validate · tflint · plan]:::iac
  end
  B --> C1 & C2 & C3 & C4
  C1 & C2 & C3 & C4 --> F{{All green +<br/>CODEOWNER approval?}}:::human
  F -- no --> X[Blocked]:::block
  F -- yes --> G[Merge to main]:::github
  subgraph REL["Release (main branch)"]
    direction TB
    H[Build image<br/>SBOM + cosign sign]:::sec --> I[Deploy staging<br/>+ smoke tests]:::runtime
  end
  G --> H
  I --> J{{Approve<br/>production}}:::human --> K[Deploy prod<br/>tag + release notes]:::runtime

  style PRC fill:#F7FEF9,stroke:#16A34A
  style REL fill:#F5F9FF,stroke:#2563EB
```

_Source: [`docs/architecture/03-cicd-pipeline.mmd`](../architecture/03-cicd-pipeline.mmd)_

### 5.4 Agent guardrail model

```mermaid
%%{init: {'theme':'base','themeVariables':{'fontFamily':'Arial','fontSize':'15px','lineColor':'#475569'}}}%%
%% layout: landscape
flowchart LR
  classDef agent fill:#EDE9FE,stroke:#7C3AED,stroke-width:2px,color:#4C1D95
  classDef guard fill:#DCFCE7,stroke:#16A34A,stroke-width:2px,color:#14532D
  classDef human fill:#FEF3C7,stroke:#D97706,stroke-width:2px,color:#78350F
  classDef kill fill:#FEE2E2,stroke:#DC2626,stroke-width:3px,color:#7F1D1D
  classDef audit fill:#F1F5F9,stroke:#475569,stroke-width:2px,color:#0F172A

  subgraph L1["Layer 1 · Inside the agent"]
    P[Role prompt<br/>.claude/agents/*.md]:::agent --> T[Tool allow-list<br/>.claude/settings.json]:::agent
    T --> H[Hooks: block secrets,<br/>protect CI / IaC / agent files,<br/>auto-format + test]:::agent
  end
  subgraph L2["Layer 2 · Platform"]
    GHP[Scoped token:<br/>contents + PR write only]:::guard --> BP[Branch protection & rulesets<br/>via Terraform]:::guard
    BP --> CHK[Required checks<br/>must be green]:::guard
  end
  subgraph L3["Layer 3 · People"]
    HUM[CODEOWNER review<br/>+ prod approval]:::human
  end
  H --> GHP
  CHK --> HUM
  KILL[[AGENTS_ENABLED=false<br/>global kill switch]]:::kill -.-> L1
  AUD[(Audit trail: run logs,<br/>turns, outcomes)]:::audit -.-> L1

  style L1 fill:#F5F3FF,stroke:#7C3AED
  style L2 fill:#F0FDF4,stroke:#16A34A
  style L3 fill:#FFFBEB,stroke:#D97706
```

_Source: [`docs/architecture/04-agent-guardrails.mmd`](../architecture/04-agent-guardrails.mmd)_

### 5.5 Infrastructure as code

```mermaid
%%{init: {'theme':'base','themeVariables':{'fontFamily':'Arial','fontSize':'15px','lineColor':'#475569'}}}%%
flowchart LR
  classDef iac fill:#CCFBF1,stroke:#0D9488,stroke-width:2px,color:#134E4A
  classDef human fill:#FEF3C7,stroke:#D97706,stroke-width:2px,color:#78350F
  classDef github fill:#F1F5F9,stroke:#475569,stroke-width:2px,color:#0F172A
  classDef runtime fill:#DBEAFE,stroke:#2563EB,stroke-width:2px,color:#1E3A8A
  classDef obs fill:#FEE2E2,stroke:#DC2626,stroke-width:2px,color:#7F1D1D

  subgraph repo["infra/ (Terraform)"]
    M1[github module: repo settings,<br/>branch protection, labels,<br/>environments, variables]:::iac
    M2[render module: staging + prod<br/>services, Postgres, env vars]:::iac
    M3[sentry module:<br/>project, alert rules]:::iac
  end
  STATE[(Remote state:<br/>HCP Terraform free)]:::iac
  PLAN[PR: terraform plan<br/>posted as comment]:::github
  APPROVE{Human review<br/>+ approval}:::human
  APPLY[main: terraform apply]:::iac
  repo --> PLAN --> APPROVE --> APPLY
  repo <--> STATE
  APPLY --> GH[GitHub]:::github
  APPLY --> RD[Render]:::runtime
  APPLY --> SN[Sentry]:::obs

  style repo fill:#F0FDFA,stroke:#0D9488
```

_Source: [`docs/architecture/05-infrastructure-as-code.mmd`](../architecture/05-infrastructure-as-code.mmd)_

---

## 6. Toolchain (all free tier or open source)

| Concern | Tool | Free? | Account needed? |
|---|---|---|---|
| Source, issues, CI, container registry | GitHub (Issues, Projects, Actions, GHCR) | Free. A private repo gets 2,000 Actions minutes/month, which is enough for the build; I'll keep the workflows lean | Already have it |
| Coding agents | Claude Code CLI + `anthropics/claude-code-action` | Uses your **Claude subscription** | Already have it |
| Java build and quality | Maven, JUnit 5, Testcontainers, JaCoCo, Spotless, Checkstyle, SpotBugs/FindSecBugs, Error Prone, ArchUnit, PIT | OSS | No |
| E2E | Playwright for Java | OSS | No |
| SAST | **Semgrep CE** (CodeQL is added when the repo goes public, since CodeQL is free only for public repos) | OSS | No |
| Secrets | Gitleaks (pre-commit + CI) | OSS | No |
| Dependencies | Dependabot (Maven, Docker, Actions, Terraform), OSV-Scanner | Free | No |
| Container/IaC scan, SBOM, signing | Trivy, Syft, cosign (keyless) | OSS | No |
| IaC | Terraform + GitHub, Render and Sentry providers; tflint | OSS | HCP Terraform (state) |
| Release | release-please (works with Maven versions) | OSS | No |
| Hosting | **Render** free web services + free Postgres | Free (sleeps when idle; free DB expires after 30 days, which Terraform makes easy to recreate) | **Yes** |
| Errors | Sentry Developer plan (Java/Spring SDK) | Free | **Yes** |
| Metrics/traces | OpenTelemetry Java agent → Grafana Cloud | Free | Optional |
| Docs site | MkDocs Material | OSS | No |
| Diagrams | Mermaid + exported SVGs | OSS | No |

**GitHub Free + private repo: what this changes.** On the Free plan, *private* repos don't get branch protection, rulesets, required reviewers on environments, or GitHub Pages. All of these are free once the repo is public. Until then, these compensating controls stand in:

| Gate | Normal enforcement (public repo) | Compensating control while private |
|---|---|---|
| Agents can't push to `main` | Branch protection | Agent workflows check out feature branches only; a hook blocks `git push` to `main`; a `guard-main.yml` workflow flags any direct push and opens an incident issue |
| Required checks before merge | Required status checks | Agents' tool allow-list excludes `gh pr merge`; the PR template checklist; you merge only when the checks are green |
| CODEOWNER approval | Rulesets + CODEOWNERS | CODEOWNERS still auto-requests your review |
| Production approval (Gate 3) | Environment required reviewers | The prod deploy is a manual `workflow_dispatch` that fails unless the actor is on an approvers list stored as a repo variable |
| Docs site | GitHub Pages | Docs render natively in GitHub (Markdown + Mermaid) |

The Terraform GitHub module has a `repo_is_public` switch. When we go public, flipping it to `true` turns on the real branch protection, rulesets, environment reviewers and Pages. Both modes will be documented.

---

## 7. Infrastructure as code: yes, include it

**Do we need it?** Strictly, no: the demo could be set up by clicking through GitHub and Render. But for a reference meant to show best practice, IaC is a must:

- **Repeatability:** anyone can rebuild the whole ecosystem from scratch with `terraform apply`. That matters on Render's free tier, where the database expires after 30 days.
- **Governance is reviewable:** branch protection, required checks, CODEOWNERS enforcement and production approvers are part of the agent guardrails. With IaC they're declared in code, reviewed in PRs, and can't drift silently.
- **Agents can propose infrastructure changes safely:** a plan on the PR, a human approves, an apply after merge.
- **Portability:** moving from Render to AWS, GCP or Azure later means swapping one Terraform module.

**What gets managed as code:**

| Layer | Tool | Resources |
|---|---|---|
| GitHub governance | Terraform `integrations/github` provider | Repo settings, branch protection/rulesets, required status checks, labels, environments (`staging`, `production` with required reviewers), Actions variables (e.g. the `AGENTS_ENABLED` kill switch) |
| Hosting | Terraform Render provider (plus `render.yaml` Blueprint as a simple fallback) | Staging and prod web services, Postgres, env vars |
| Monitoring | Terraform Sentry provider | Project, alert rules |
| Local environment | Docker Compose + Dev Container | Postgres, app, observability stack |

**Bootstrap order:** a one-time `make bootstrap` that you run, with a token from your account, sets up Terraform state and GitHub governance. After that, every infrastructure change flows through PRs.

**State:** HCP Terraform free tier (a free account; still needs confirmation). The alternative is storing state in a private bucket on a cloud account you already have.

---

## 8. Repository layout

```
agentic-sdlc-reference-1/
├── CLAUDE.md                     # Project context & rules every agent reads
├── AGENTS.md                     # Human-readable agent roster & escalation rules
├── .claude/
│   ├── settings.json             # Permissions, tool allow/deny lists, hooks
│   ├── agents/                   # triage.md, spec.md, implementer.md, reviewer.md, ...
│   ├── commands/                 # /spec, /implement, /review, /release
│   └── hooks/                    # protect-paths.sh, block-secrets.sh, post-edit-format.sh
├── .github/
│   ├── workflows/                # ci.yml, security.yml, iac.yml, agent-*.yml, release.yml, deploy.yml
│   ├── ISSUE_TEMPLATE/  PULL_REQUEST_TEMPLATE.md  CODEOWNERS  dependabot.yml
├── specs/                        # 000-template.md, 001-*.md ...
├── app/                          # Spring Boot application (Maven module)
│   ├── src/main/java/...         # domain / application / web / persistence packages
│   ├── src/main/resources/       # application.yml, db/migration (Flyway)
│   └── src/test/java/...         # unit, integration (Testcontainers), ArchUnit
├── web/                          # React + TypeScript UI (Maven module, frontend-maven-plugin)
├── e2e/                          # Playwright for Java tests (Maven module)
├── infra/                        # Terraform: modules/github, modules/render, modules/sentry, envs/
├── deploy/                       # Dockerfile, docker-compose.yml, render.yaml
├── docs/
│   ├── architecture/             # Mermaid sources + rendered SVGs
│   ├── adr/                      # Architecture Decision Records
│   ├── guides/                   # developer-guide, agent-playbook, onboarding
│   └── runbooks/                 # deploy, rollback, incident, agent kill switch, rebuild infra
├── pom.xml  mvnw  .mvn/  .devcontainer/  .pre-commit-config.yaml  Makefile  mkdocs.yml
```

---

## 9. Documentation deliverables

1. **README**: what this is, plus a 5-minute quick start.
2. **Ecosystem overview**: the diagrams above, with explanation.
3. **Developer guide**: daily work with agents: local Claude Code, slash commands, writing good issues and specs, reviewing agent PRs, when *not* to use an agent.
4. **Agent playbook**: each agent's purpose, triggers, permissions and prompt, and how to add or tune one.
5. **Governance and security**: guardrails, human gates, secrets, audit trail, kill switch, data/IP considerations.
6. **IaC guide**: bootstrap, making infra changes via PR, rebuilding the environment.
7. **Runbooks**: deploy, rollback, incident, rotating tokens, turning agents off.
8. **ADRs**: about 7 initial records (spec-driven development, trunk-based development, agent permission model, Java/Spring stack, React UI served by Spring Boot, Terraform for governance, Render hosting).
9. **Metrics**: DORA metrics plus agent metrics (PR acceptance rate, rework rate, CI-fix loops, escaped defects).
10. **Org rollout guide**: Phase 1, AI review only → Phase 2, spec + implement on low-risk work → Phase 3, wider autonomy.
11. **Word copies of every document**: `docs/word/*.docx`, generated by `tools/docs/build-word.sh` with the coloured diagrams embedded. The Markdown is the source of truth and the Word files are regenerated from it, so they never drift.
12. **Colour-coded diagrams**: Mermaid sources in `docs/architecture/*.mmd`, rendered to SVG and PNG by `tools/docs/render-diagrams.sh`, all using one colour key.
13. **LinkedIn post and project entry**: `docs/linkedin/linkedin-post.md`, ready to publish once the demo is complete.

---

## 10. Claude subscription vs API key

**I can't check your Anthropic account from here** (I have no access to your logins). To check it yourself:

- **API key:** sign in at **console.anthropic.com** with the same email. If "API Keys" lists nothing and "Billing" shows no credits, you don't have one. A Claude Pro/Max subscription and the API Console are **separate products with separate billing**.
- **Subscription (what we'll use):** a Pro or Max subscription can power the GitHub Actions agents. You generate a long-lived token on your laptop and store it as a repo secret:

  ```bash
  claude setup-token
  ```

  Save the printed token as the GitHub repo secret `CLAUDE_CODE_OAUTH_TOKEN` (repo → Settings → Secrets and variables → Actions). Don't paste it into this chat. Alternatively, run `/install-github-app` inside Claude Code on your laptop, which installs the Claude GitHub App and sets the secret for you.

**Trade-offs to know:**
- Agent runs in CI count against your subscription's usage limits. With heavy use, agent jobs may hit limits and need to be retried later. Max handles this better than Pro.
- The subscription is tied to you personally, which is fine for a demo. For team or production rollout, the guide will recommend an org-owned API key or a Team/Enterprise plan with spend controls.
- Guardrails I'll add: per-run turn limits, concurrency limits (one agent job at a time per PR), and agents only trigger for repo collaborators.

---

## 11. Accounts and actions for you

| # | What | Required? | Cost | Action |
|---|---|---|---|---|
| 1 | **GitHub** | Required | Free | **Reconnect GitHub for this session** at https://claude.ai/connect-github and install the Claude GitHub App on your account. This session's GitHub token is currently invalid, so I can't create the repo yet. Also tell me your GitHub plan (Free/Pro/Team) |
| 2 | **Claude subscription token** | Required (agents in CI) | Included in your plan | Run `claude setup-token` on your laptop once the repo exists, then save it as the repo secret `CLAUDE_CODE_OAUTH_TOKEN` |
| 3 | **Render** (render.com) | Required | Free | Sign up with GitHub. Later, create an API key (Account Settings → API Keys) for Terraform |
| 4 | **HCP Terraform** (app.terraform.io) | Required for IaC state | Free tier | Sign up, create an org; later create a team/user API token |
| 5 | **Sentry** (sentry.io) | Recommended | Free | Sign up. Later, create an auth token for Terraform |
| 6 | Grafana Cloud | Optional | Free | Only if you want metrics dashboards |

I'll tell you exactly when and where to add each token as a GitHub secret. **No secrets ever go in chat or in the repo.**

---

## 12. Execution plan (after approval)

| Phase | Deliverable | Verification |
|---|---|---|
| 0. Setup | Create private repo `agentic-sdlc-reference-1`, initial commit | Repo exists, CI runs |
| 1. App skeleton | Spring Boot API, Flyway, React UI, Docker, compose, devcontainer, pre-commit | `./mvnw verify` and `docker compose up` green here |
| 2. CI gates | ci.yml + security.yml with all Java and security gates | A deliberately bad PR (failing ArchUnit rule, leaked fake secret) gets blocked |
| 3. IaC | Terraform modules (GitHub, Render, Sentry), iac.yml plan/apply workflow, bootstrap script | `terraform validate/plan` green; you run bootstrap once |
| 4. Agents | `.claude/` agents, hooks, permissions, agent-*.yml workflows | Each agent run on a seeded issue, with the resulting PRs as evidence |
| 5. Release & deploy | release-please, signed images + SBOM, Render staging/prod with approval gate | Tagged release, `cosign verify` passes, live staging URL |
| 6. Observability | OpenTelemetry Java agent, Sentry, agent metrics report | A test error shows in Sentry; the Ops agent files an issue |
| 7. Docs | Guides, ADRs, runbooks, diagrams (SVG), MkDocs config | Docs render on GitHub; the site goes live when the repo is public |
| 8. Demo | Issue → prod walkthrough script using the seeded backlog | End-to-end run recorded in the docs |
| 9. Go public | Checklist: history scan for secrets, enable CodeQL + Pages + rulesets, flip visibility | You approve the switch to public |

**Tools I'll install in the build environment:** JDK 21 (Temurin), Maven, Docker, Terraform, tflint, the Claude Code CLI, pre-commit, gitleaks, trivy, syft, cosign, osv-scanner, semgrep, actionlint, the Mermaid CLI, and MkDocs.

**Where work happens:** this session runs in a cloud container, not on your laptop. I'll build and test everything here and push to GitHub, and you clone it to your laptop. A few steps need your laptop or your browser: account sign-ups, `claude setup-token`, saving secrets, and the one-time `make bootstrap`.

---

## 13. Risks & mitigations

| Risk | Mitigation |
|---|---|
| Agents produce plausible but wrong code | Spec-first acceptance criteria, ArchUnit design rules, coverage + mutation testing, required human review |
| Prompt injection via issues or PR comments | Agents run only for collaborators; no deploy secrets in agent jobs; protected paths enforced by hooks and CODEOWNERS |
| Subscription usage limits | Turn limits, concurrency limits, agents on demand rather than on every push; documented upgrade path to an API key or Team plan |
| Actions minutes on a private repo (2,000/month) | Path filters, caching, a nightly-only PIT run; unlimited once the repo is public |
| Render free-tier limits | Documented; recreated with Terraform; the hosting module is swappable for a cloud provider |
| Terraform with excessive permissions | Fine-grained tokens scoped to this repo; apply only from `main` via a human-approved environment |
| Over-trust in AI review | The AI reviewer can't approve; a human CODEOWNER is required |

---

## 14. Decisions log

| Topic | Decision |
|---|---|
| Backend | Java 21, Spring Boot 3, Maven |
| UI | React + TypeScript (Vite), built by Maven, served by Spring Boot |
| Repo | `agentic-sdlc-reference-1`, private until demo-ready (GitHub Free) |
| Agent auth | Claude subscription via `CLAUDE_CODE_OAUTH_TOKEN` |
| Hosting | Render free tier |
| IaC | Terraform (GitHub, Render, Sentry providers), state in HCP Terraform free |
