# Spec: recreate the agentic SDLC reference setup

| | |
|---|---|
| Purpose | A requirements spec to give a Claude Code agent so it can rebuild this whole setup from an empty repository, with every known pitfall designed out |
| Audience | The building agent (primary) and the person who supervises it |
| Companion | [lessons-learned.md](lessons-learned.md) explains each pitfall that the **P-** rules below prevent |
| Status | Reference. Adapt names, accounts and hosts to your organisation |

## How to use this spec

Give this file to Claude Code in an empty repository, with this instruction:

> Build the system this spec describes, phase by phase. At the end of each phase, run its
> verification steps and show me the results before you start the next phase. Treat every
> **P-** rule as a hard requirement. Stop and ask when an input marked *(person)* is missing.
> Never ask me to paste a secret into chat.

Requirement IDs (`R-…`) are stable, so the person can say "R-AGT-6 isn't met" in review.
"Must" means required. "Should" means do it unless you write down why not.

---

## 1. Goal

Build a small but real product, **TaskFlow** (a task tracker with an API and a web UI), whose real
purpose is to show an **agentic software development lifecycle**:
- AI agents triage issues, write specs, implement, test, review, fix CI, write release notes and
  docs, and investigate production errors.
- Deterministic gates (tests, coverage, static analysis, security scans, architecture rules) and
  **three human gates** decide what ships:
  1. spec approval;
  2. code merge;
  3. production deploy.

Success means a demo loop works end to end without anyone touching code: an issue becomes a
triaged issue, then an approved spec, then an agent PR. The PR goes green and is reviewed, then
released, deployed to staging, and promoted to production. Every step leaves an audit trail.

## 2. Inputs and decisions (confirm before Phase 1)

| ID | Input | Default in the reference build |
|---|---|---|
| D-1 | Backend language and build tool *(person)* | Java 21, Spring Boot 4, Maven wrapper |
| D-2 | UI *(person)* | React + TypeScript (Vite), built by Maven, served by Spring Boot |
| D-3 | Git host and plan *(person)* | GitHub Free, private until demo-ready, then public |
| D-4 | Claude access *(person)* | A Claude subscription, no API key. Agents use `CLAUDE_CODE_OAUTH_TOKEN` from `claude setup-token` |
| D-5 | Hosting *(person)* | Render free tier: two web services (staging, production) and two Postgres 16 databases |
| D-6 | IaC and state | Terraform 1.10 or newer; state in HCP Terraform (free) with **local** execution |
| D-7 | Observability | Sentry (errors), OpenTelemetry Java agent, optional Grafana Cloud |
| D-8 | Code quality service | SonarCloud (GitHub App, free for public repos and some private ones) |
| D-9 | The person's laptop OS and shell *(person)* | Windows with Git Bash. Bootstrap runs there |
| D-10 | Repository name and owner *(person)* | `<owner>/agentic-sdlc-reference-1` |
| D-11 | Sentry region *(person)* | US (`sentry.io`) or EU (`de.sentry.io`). Ask; don't assume |

**P-0:** write the decisions into `docs/adr/` as short ADRs before writing code.

## 3. Accounts the person creates (all free)

The agent must produce [accounts.md](accounts.md)-style instructions with exact scopes. It must
never collect the values itself.

| Account | Produces | Exact scopes / notes |
|---|---|---|
| Claude | `CLAUDE_CODE_OAUTH_TOKEN` | `claude setup-token`; install the Claude GitHub App with `/install-github-app` |
| HCP Terraform | `TF_API_TOKEN`, organization, workspace | Workspace execution mode **Local** |
| GitHub fine-grained PAT, Terraform | `TF_GITHUB_TOKEN` | This repo only: Administration, Environments, Variables, Issues, Contents (read/write) |
| GitHub fine-grained PAT, release | `RELEASE_PLEASE_TOKEN` | This repo only: Contents, Pull requests, Issues (read/write). **P-3** |
| GitHub classic PAT, image pull | `GHCR_READ_TOKEN` | `read:packages` only, used by Render to pull the private image (GHCR doesn't accept fine-grained tokens) |
| Render | `RENDER_API_KEY`, `RENDER_OWNER_ID` | Account API key; owner id `usr-…` or `tea-…` |
| Sentry | `SENTRY_AUTH_TOKEN`, organization and team slugs, region | A **personal** token: `project:admin`, `project:read`, `org:read`, `team:read`. **P-6** |
| SonarCloud | GitHub App installation | Import the repo; automatic analysis |

## 4. Pitfall rules (hard requirements)

Each rule prevents a problem met in the reference build. The section numbers point into
[lessons-learned.md](lessons-learned.md).

**Platform and governance**
- **P-1 (§1.1):** on GitHub Free private repos, implement all of these:
  - a `Guard main` workflow that opens an incident for any commit not from a merged PR;
  - a `PROD_APPROVERS` actor check in the production deploy;
  - a staging-first check.

  Switch to rulesets when the repo goes public.
- **P-2 (§1.2):** Gate 2 requires *every* check green, third-party ones included. The reviewer
  agent reads check-run annotations (`/check-runs/{id}/annotations`) and lists any non-green check
  as blocking.
- **P-3 (§1.3):** use `RELEASE_PLEASE_TOKEN` for release-please and for any automation that must
  trigger further workflows. Remember that `GITHUB_TOKEN` events don't trigger workflows, except
  `workflow_dispatch` and `repository_dispatch`.
- **P-4 (§1.4):** every agent workflow checks out with `persist-credentials: false`, so the Claude GitHub App token is git's only credential and agent pushes come from `claude[bot]`, not `github-actions[bot]`. Phase 4 verification includes one agent fix push whose CI runs start without approval, and one deliberately broken agent branch on which the CI fixer starts (`GITHUB_TOKEN` activity never starts `workflow_run`).
- **P-4b (§1.5):** the mention and CI-fixer agents set `restrict_untrusted_prs: false` only for PRs authored by `claude[bot]` or `claude/*` branches in the repo, so they can run `./mvnw` and `npm` on agent PRs. Every other PR keeps the default.
- **P-4c (§1.7):** repository visibility is changed only through Terraform's `repo_is_public`, never in the GitHub UI.

**Secrets and bootstrap**
- **P-5 (§2.1):** write secrets as `printf '%s' "$value" | gh secret set NAME`. Never use
  `--body -`. Bootstrap verifies afterwards that each secret exists (`gh secret list`).
- **P-6 (§2.3–2.4):** the Sentry token is a personal token, and the API base URL comes from the
  region setting.
- **P-7 (§2.2):** bootstrap reads `${BOOTSTRAP_CONFIG:-$HOME/.config/agentic-sdlc/bootstrap.env}`
  as KEY=VALUE data. It never sources the file, accepts CRLF, quotes, `export` and trailing
  comments, ignores unknown keys, and warns if the file is world-readable. A committed
  `bootstrap.env.example` shows the format, and `.gitignore` blocks `bootstrap.env`.
- **P-8 (§3):** the entry point is `bash infra/bootstrap.sh`; `make bootstrap` is only a wrapper.
  Before any work, the script checks `gh` (logged in), `terraform` (1.10 or newer), `jq` and
  bash 4+, and prints install hints for anything missing.
- **P-9 (§3):** commit `.gitattributes` (`* text=auto`, `*.sh text eol=lf`,
  `*.cmd text eol=crlf`) in the very first commit.
- **P-10 (§3):** only Terraform creates labels. Seed demo issues *after* the first apply, and use
  `import` blocks for anything that already exists.

**Agents**
- **P-11 (§5.1):** never set `track_progress` on label- or issue-triggered agent workflows. The
  job's `if:` is the trigger, and the prompt tells the agent to comment when it starts and when it
  finishes.
- **P-12 (§5.2):** every agent workflow step running `anthropics/claude-code-action` has
  `id: claude` and is followed by two steps (both `if: always()`):
  - one that prints `::warning title=Agent tool call denied::…` for every
    `.permission_denials[]` entry in the `execution_file`;
  - one that uploads the `execution_file` as artifact `agent-transcript-<job>-<attempt>`, kept for
    14 days.
- **P-13 (§5.2):** for each agent, derive `--allowedTools` from the commands its instructions
  tell it to run. A `scripts/check-agent-tools` test (or a review checklist) asserts each command
  named in `.claude/agents/<name>.md` is allowed in its workflow.
- **P-14 (§5.3):** workflows triggered by other agents' pushes set
  `allowed_bots: "claude[bot],github-actions[bot]"`. The job's `if:` keeps the trust filter.
- **P-15 (§5.4):** agent workflow changes land in their own PR, before PRs that depend on them.
  If the action says the "workflow file differs from the default branch", update the PR branch
  from `main`.
- **P-16 (§5.5):** every agent run ends with exactly one comment, even if it changed nothing. The
  CI fixer classifies infrastructure failures (registry, rate limit, network, runner) and reports
  them instead of changing code.
- **P-17 (§5.6):** turn on `AGENTS_ENABLED` *before* seeding issues. Triage has a
  `workflow_dispatch` input `issue` for catch-up runs. Triage ignores issues by people without
  write access and by bots.
- **P-18 (§5.8):** even urgent fixes get a spec PR first.

**Build and test**
- **P-19 (§4):** frontend-maven-plugin binds Node install and `npm ci` to `initialize`.
- **P-20 (§4):** integration tests are named `*IntegrationTest` so Surefire runs them, unless
  failsafe is configured on purpose.
- **P-21 (§4):** ArchUnit rules use fully qualified project packages
  (`com.example.taskflow.persistence..`), never `..persistence..`.
- **P-22 (§4):** domain objects validate in static factories, not constructors (SpotBugs
  `CT_CONSTRUCTOR_THROW`).
- **P-23 (§4):** base images come from ECR Public (`public.ecr.aws/docker/library/...`), with a
  `BASE_IMAGE` build argument for local overrides. CI allows one re-run for registry rate limits.
- **P-24 (§4):** UI tests wait on conditions (`waitFor`, `findBy…`), never on sleeps. Flaky tests
  are filed as bugs.
- **P-24b (§4):** MockMvc tests pass query values with `.param(...)`, never pre-encoded in the URL string. User text that reaches a request URL in the UI is guarded by a validating regex that throws, then encoded (SonarCloud's request-forgery rule).
- **P-24c (§5.5c):** every agent that pushes runs the full checks for what it changed before pushing (lint, tests, at least the affected module's `verify`).

**Hosting and deploy**
- **P-25 (§6.1):** first-run order is:
  1. release an image;
  2. bootstrap creates the Render services;
  3. deploy.

  Bootstrap skips creating services, with a notice, while no image exists.
- **P-26 (§6.2):** each Render web service gets its env vars from a `terraform_data` hash, with
  `lifecycle { replace_triggered_by = [terraform_data.app_config[each.key]] }`. Terraform writes
  service IDs and URLs to Actions variables. No workflow or doc hard-codes a service URL.
- **P-27 (§6.3):** JDBC host, database and user are parsed with `regex()` from
  `connection_info.internal_connection_string`.
- **P-28 (§6.4):** the deploy script handles `202` with an empty body by finding the deploy by
  image digest. All `jq` access is null-safe.
- **P-29 (§6.5, §7.1):** smoke tests retry readiness for up to 5 minutes (cold start), then retry
  the version check for up to 3 minutes (traffic switch-over). Any other version after that
  fails.
- **P-30 (§7.2):** the production gate checks a staging deployment's status *history*:
  `any(.[]; .state == "success")`.
- **P-31 (§7.5):** pin every action to a full commit SHA, with the version in a comment. For
  annotated tags, use the peeled commit (`^{}`).

**Terraform**
- **P-32 (§8):** every module has `versions.tf` with `required_providers`. List variables are
  built as JSON with `jq -c`. Plans in CI run with `apply=false` by default. Document exactly when
  apply happens.

**Security and ops**
- **P-33 (§9):** LLM agents never receive cloud or observability tokens. Deterministic steps
  fetch the data, and agents read the files.
- **P-34 (§9):** scanner false positives get inline ignores with a justification. Scanners are
  never disabled. Gitleaks jobs get `pull-requests: read`.
- **P-35 (§6.5):** the ops agent retries a failed health probe after a 90-second wait before it
  files an issue, and quotes both attempts.

**Building-agent environment**
- **P-36 (§10):** if the building agent's network is restricted:
  - use GitHub REST, not GraphQL. Dispatch workflows with
    `gh api -X POST repos/O/R/actions/workflows/F/dispatches`;
  - validate Terraform against a local provider mirror;
  - read hosting state through Actions logs;
  - hand local-only steps to the person as copy-paste commands, naming the shell.

---

## 5. Functional requirements: the product

| ID | Requirement | Acceptance |
|---|---|---|
| R-APP-1 | REST API `/api/tasks`: list (optional `status` filter and `q` text search over title and description: case-insensitive, max 100 characters after trimming, 400 if longer), get, create, change status, change or clear due date, delete, `PUT /api/tasks/{id}/tags` (replace the task's tags; max 10, case-insensitive unique, 409 if a new tag is created concurrently), an optional `tags` list on create, a `tags` field in every task response, and `GET /api/tasks/{id}/history` (status history, oldest first; each entry has `fromStatus` (null on creation), `toStatus` and `changedAt`; 404 for an unknown task) | `@WebMvcTest` per endpoint; OpenAPI at `/v3/api-docs` |
| R-APP-2 | Task: id (UUID), title (1–200 characters), description, status TODO/IN_PROGRESS/DONE, due date, overdue flag, created/updated, `@Version`. Every creation and real status change is recorded as a history entry; setting the current status again records nothing, and deleting a task deletes its history | Domain unit tests; invalid input gives a 400 ProblemDetail |
| R-APP-3 | Errors are RFC 9457 `ProblemDetail`: 404 for not found, 400 for invalid input, 409 for an optimistic-lock conflict, with fixed, non-leaking messages | `@WebMvcTest` for each mapping |
| R-APP-4 | PostgreSQL 16 with a Flyway migration per schema change. Applied migrations are never edited | A Testcontainers integration test per persistence path |
| R-APP-5 | The UI lists, creates, changes status, sets due dates and deletes tasks, shows a task's status history (History button), and shows load and error states. Task ids are validated as UUIDs before building request URLs | Vitest and Testing Library; one Playwright journey |
| R-APP-6 | Actuator: `health/readiness`, `health/liveness` and `info` with `build.version`. JSON logs. A `Clock` is injected | The smoke test reads `build.version` |
| R-APP-7 | Layers: web → application → domain ← persistence. Entities never leave web. Constructor injection only. No `System.out` | An ArchUnit test |
| R-APP-8 | `POST /api/tasks` is limited per client to 30 a minute (`TASKFLOW_CREATE_LIMIT_PER_MINUTE`, minimum 1). Over the limit gives a 429 `ProblemDetail` with a `Retry-After` header; other endpoints are not limited. The client is the remote address. The rightmost `X-Forwarded-For` entry is used only when `TASKFLOW_TRUST_PROXY=true`, which Render needs (set through `infra/`). At most `TASKFLOW_RATE_LIMIT_MAX_CLIENTS` (default 10000) clients are tracked | Filter and limiter unit tests; a Testcontainers integration test |

## 6. Requirements: the delivery system

### 6.1 Repository and conventions

| ID | Requirement |
|---|---|
| R-REPO-1 | Layout: `app/`, `web/`, `e2e/` (Maven modules), `deploy/`, `infra/`, `specs/`, `docs/{guides,runbooks,adr,architecture,word}`, `tools/`, `.claude/`, `.github/` |
| R-REPO-2 | `CLAUDE.md` has the golden rules (no spec, no code; never push to `main`, merge or deploy; never weaken a gate; don't touch guardrail paths; no secrets; stay in scope; hand off after 3 failures), the stack, commands, architecture, testing expectations and the definition of done |
| R-REPO-3 | `AGENTS.md` lists each agent's trigger, what it does and what it may not do, plus the human gates, guardrail layers and escalation |
| R-REPO-4 | `specs/000-template.md` (Problem, Acceptance criteria in Given/When/Then, Design, Test plan, Out of scope, Risks). Spec header `\| Issue \| #N \|` |
| R-REPO-5 | Conventional Commits; PR title = squash commit; PR template with What & why, verification, risk and authorship; CODEOWNERS; issue forms that add `needs-triage` |

### 6.2 Deterministic gates (CI)

| ID | Requirement | Acceptance |
|---|---|---|
| R-CI-1 | `./mvnw verify` is the single definition of green: Spotless (google-java-format), Checkstyle, SpotBugs + FindSecBugs, JaCoCo ≥ 80% lines, ArchUnit, unit, WebMvc and Testcontainers tests, plus the UI's Vitest, oxlint and Prettier | It runs on every PR and push |
| R-CI-2 | End-to-end: Playwright for Java against the packaged app and Postgres | A CI job |
| R-CI-3 | Security workflow: Gitleaks, Semgrep, OSV-Scanner, Trivy (filesystem and IaC), on PRs, `main` and weekly | P-34 |
| R-CI-4 | PR checks: Conventional PR title, actionlint, a small-batch check (warn above 400 changed lines) | |
| R-CI-5 | Guardrail hook tests run in CI (`.claude/hooks/test-hooks.sh`) | 30+ cases |
| R-CI-6 | Dependabot for Maven, npm, Actions, Docker and Terraform | |

### 6.3 Agents

| ID | Agent | Trigger | Must | Must not |
|---|---|---|---|---|
| R-AGT-1 | triage | issue opened by a trusted author; `workflow_dispatch(issue)` | label `type:*` and `size:*`, find duplicates, ask at most 3 questions, remove `needs-triage`, propose splits for L | write code, close issues, add `agent:*` |
| R-AGT-2 | spec-writer | label `agent:spec` | branch `claude/<n>-spec-<slug>`, write `specs/NNN-*.md` from the template, open a PR saying "merging approves the spec" | touch `app/`, `web/` |
| R-AGT-3 | implementer | label `agent:implement` | find the merged spec, work test-first, get `./mvnw verify` green, open a PR with `Closes #n` and AC→test mapping, label `agent-authored`; draft PR plus `needs-human` after 3 failed attempts | merge, push to `main`, edit guardrail paths |
| R-AGT-4 | reviewer (+ test-engineer, security-reviewer) | PR opened or updated by a trusted author or `claude[bot]` | one sticky summary: verdict ✅/⚠️/❌, an AC coverage table, items tagged `[blocking]`/`[suggestion]`/`[question]`, any non-green check (P-2) | approve or merge |
| R-AGT-5 | mention | `@claude` in a comment or review by a trusted author | do the requested change on the PR branch and report | act on untrusted authors |
| R-AGT-6 | ci-fixer | `workflow_run` CI failed on `claude/*` | fix the root cause (at most 3 attempts, then `needs-human`), classify infrastructure failures (P-16) | skip or weaken checks |
| R-AGT-7 | release-notes | release-please PR | human-readable notes | deploy |
| R-AGT-8 | docs-writer | PR merged | a docs PR if behaviour changed, otherwise a comment saying why not | change code |
| R-AGT-9 | ops-investigator | daily schedule, `workflow_dispatch(question)` | read data a deterministic step collected (P-33), retry probes (P-35), file reproducible bug issues | restart, roll back, change infra |
| R-AGT-10 | metrics | weekly | an issue reporting lead time, agent run counts, CI pass rate, change failure rate, and runs with tool denials counted separately | |

Shared requirements for every agent:
- **R-AGT-11:** pinned `anthropics/claude-code-action`, `claude_code_oauth_token`, `--agent <name>`,
  a minimal `--allowedTools`, and minimal job `permissions:`.
- **R-AGT-12:** the P-11 to P-16 rules apply.
- **R-AGT-13:** the kill switch `vars.AGENTS_ENABLED == 'true'` is in every agent job's `if:`.
- **R-AGT-14:** guard hooks in `.claude/hooks/` block:
  - edits to `.github/`, `.claude/`, `infra/`, `config/`, `CLAUDE.md` and `AGENTS.md`;
  - secrets in files;
  - `git push` to `main` and force pushes;
  - `gh pr merge` and `gh pr review --approve`;
  - `terraform apply` and `terraform destroy`.

  `.claude/settings.json` has matching deny rules.

### 6.4 Release and deploy

| ID | Requirement | Acceptance |
|---|---|---|
| R-REL-1 | release-please (P-3) keeps a release PR. Merging it tags `vX.Y.Z` and updates `CHANGELOG.md` and the pom versions | |
| R-REL-2 | The release job builds the image (non-root user, OTel agent; P-23) and pushes it to GHCR. It signs the image with cosign (keyless) and attaches an SBOM | `cosign verify` in the deploy job |
| R-REL-3 | Staging deploys automatically after a release | Smoke test passes (P-29) |
| R-DEP-1 | `deploy.yml` (`workflow_dispatch`: environment, version): resolve the tag to a digest, verify the signature, check P-1/P-30 for production, deploy by digest (P-28), record a GitHub deployment, smoke test | |
| R-DEP-2 | Rollback = deploy the previous version through the same workflow | A runbook |

### 6.5 Infrastructure as code

| ID | Requirement |
|---|---|
| R-IAC-1 | `infra/` root with `modules/github` (repo settings, topics, labels, variables, secrets, environments), `modules/render` (two Postgres databases and two web services; P-25 to P-27) and `modules/sentry` (project, client key; P-6, using `dsn["public"]`) |
| R-IAC-2 | `iac.yml`: fmt, validate and tflint; plan on PRs; apply on push to `main` for `infra/**` only when the actor is in `PROD_APPROVERS`; `workflow_dispatch(apply=false)` checks for drift |
| R-IAC-3 | `infra/bootstrap.sh`: the one-time laptop run (P-5, P-7, P-8, P-10), passing `"$@"` to `terraform plan` so `-replace` works |

### 6.6 Observability

| ID | Requirement |
|---|---|
| R-OBS-1 | Sentry Java SDK, with the DSN from Terraform passed in as an environment variable; the release is set to the app version |
| R-OBS-2 | OpenTelemetry Java agent in the image, off unless an endpoint is configured |
| R-OBS-3 | `tools/ops/collect.sh` gathers health, Sentry issues and recent deploys into files for the ops agent (P-33) |

### 6.7 Documentation

| ID | Requirement |
|---|---|
| R-DOC-1 | Guides: ecosystem overview, accounts, developer guide, agent playbook, governance, IaC guide, observability, metrics, rollout, demo script, lessons learned |
| R-DOC-2 | Runbooks: deploy, rollback, incident, rotate tokens, agents kill switch, rebuild infra |
| R-DOC-3 | ADRs for every decision in §2 and for P-1, P-26 and signed-by-digest deploys |
| R-DOC-4 | Colour Mermaid diagrams (legend, ecosystem, change lifecycle, CI/CD, guardrails, IaC), rendered to SVG and PNG |
| R-DOC-5 | `tools/docs/build-word.sh` builds a `.docx` for each Markdown doc, plus one combined handbook (pandoc; landscape sections for wide diagrams). Commit only `.docx` files whose content changed |

## 7. Phases and exit criteria

Each phase ends with the listed verification, shown to the person.

| Phase | Builds | Verification (all must pass) |
|---|---|---|
| 0. Decide | §2 inputs, ADRs, a proposal doc for the person to review | The person approves the proposal |
| 1. Skeleton | P-9, repo layout, CLAUDE.md, AGENTS.md, spec template | The first commit includes `.gitattributes` |
| 2. Product + gates | R-APP-*, R-CI-1/2 | `./mvnw verify` green locally; e2e green; coverage ≥ 80% |
| 3. CI + security | R-CI-3..6, P-31, P-34 | All workflows green on `main`; actionlint clean |
| 4. Agents + guardrails | R-AGT-*, hooks and hook tests | Hook tests pass. Each agent runs once on a throwaway issue or PR, with **zero denial warnings** and one final comment (P-12, P-16) |
| 5. IaC | R-IAC-*, P-32 | `terraform validate` and tflint clean; bootstrap dry run with fake `gh`/`terraform` |
| 6. Release + deploy | R-REL-*, R-DEP-*, deploy scripts | `render-deploy.sh` and `smoke-test.sh` tested against fakes, covering 202-without-body, old-version-then-new and never-switches |
| 7. Person's bootstrap | §3 accounts; the person runs bootstrap | Secrets present (`gh secret list`), labels created by Terraform, services skipped until an image exists (P-25) |
| 8. First release | Merge the release PR; re-run bootstrap; deploy staging, then production | Staging and production smoke tests pass; production gate checked (P-30) |
| 9. Docs | R-DOC-* | Every doc has a `.docx`; the handbook builds |
| 10. Demo loop | Turn agents on (P-17), seed issues, run one issue through all three gates | An issue closed by an agent PR, released and in production; metrics issue posted |

## 8. Definition of done

- [ ] Every R-requirement is met, and every P-rule is implemented or has a written reason in an
      ADR.
- [ ] One full demo loop completed (Phase 10), with transcripts kept and zero unexplained denial
      warnings.
- [ ] On `main`, CI, Security, Release, IaC (plan, no drift) and Guard main are green.
- [ ] The person can rotate any token by following `docs/runbooks/rotate-tokens.md` alone.
- [ ] Making the repo public is a checklist: switch to rulesets, set `GUARD_MAIN_ENABLED=false`,
      re-check SonarCloud and secret scanning.
