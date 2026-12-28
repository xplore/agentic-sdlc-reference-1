# Spec: recreate the agentic SDLC reference setup

| | |
|---|---|
| Purpose | A requirements spec to give a Claude Code agent so it can rebuild this whole setup from an empty repository, with every known pitfall designed out |
| Audience | The building agent (primary) and the person who supervises it |
| Companion | [lessons-learned.md](lessons-learned.md) explains each pitfall that the **P-** rules below prevent. This spec works without it |
| Status | Reference, with every problem found up to v0.28.0. See [what is not proven](#10-what-this-spec-does-not-prove) |
| Checked | Last checked against commit `3a3a03f` (v0.28.0) on 2026-12-28, together with all other documents |

## How to use this spec

1. The person works through [§3](#3-accounts-and-checks-before-phase-1) and answers the questions in
   [§2](#2-inputs-and-decisions-confirm-before-phase-1). About an hour.
2. Give this file to Claude Code in an empty repository, with this instruction:

> Build the system this spec describes, phase by phase. At the end of each phase, run its
> verification steps and show me the results before you start the next phase. Treat every
> **P-** rule as a hard requirement, and run its proof. Stop and ask when an input marked
> *(person)* is missing. Never ask me to paste a secret into chat.

3. The person reviews each phase's proof, not just its summary.

Requirement IDs (`R-…`, `P-…`) are stable, so the person can say "R-AGT-6 isn't met" in review.
"Must" means required. "Should" means do it unless you write down why not. **[+]** marks a
requirement that goes further than the reference repository, because the reference was bitten there.

**The five ideas that prevent most of the trouble:**
1. **Start public, with rulesets.** Private repositories on GitHub Free have no required checks.
2. **Test the wiring, not only the scripts.** Most late failures were workflows that never started,
   variables that arrived empty, or denied commands inside a green run. Every workflow is run once
   for real, on the event that will start it, before anything depends on it.
3. **Measure on the real container size.** 512 MB and a fraction of a CPU behave unlike a laptop.
4. **Order matters.** Image, then services, then deploy. Agents on, then issues.
5. **Say who can do each step.** Agents can't edit guardrails or run Docker. Plan those parts for
   CI or the person from the start.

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

| ID | Input | Recommended |
|---|---|---|
| D-1 | Backend language and build tool *(person)* | Java 21, Spring Boot 4, Maven wrapper |
| D-2 | UI *(person)* | React + TypeScript (Vite), built by Maven, served by Spring Boot |
| D-3 | Git host, plan and visibility *(person)* | GitHub Free, **public from the first commit**. If it must be private, use GitHub Team, or accept the weaker controls in P-1 |
| D-4 | Claude access *(person)* | A Claude subscription, no API key. Agents use `CLAUDE_CODE_OAUTH_TOKEN` from `claude setup-token`. Every agent run counts against its limits |
| D-5 | Hosting *(person)* | Render free tier: two web services (staging, production) sharing **one** free Postgres 16 instance, one schema each |
| D-6 | IaC and state | Terraform 1.10 or newer; state in HCP Terraform (free) with **local** execution |
| D-7 | Observability | Sentry (errors). OpenTelemetry Java agent in the image but **off**: it does not fit comfortably in 512 MB (P-38) |
| D-8 | Code quality service | SonarCloud (GitHub App, free for public repos) |
| D-9 | The person's laptop OS and shell *(person)* | Windows with Git Bash. Bootstrap runs there |
| D-10 | Repository name and owner *(person)* | `<owner>/agentic-sdlc-reference-1` |
| D-11 | Sentry region *(person)* | US (`sentry.io`) or EU (`de.sentry.io`). Ask; don't assume |
| D-12 | Who holds the three gates *(person)* | People. Handing a gate to an agent is optional and comes last ([Phase 11](#7-phases-and-exit-criteria)) |
| D-13 | Does a production deploy wait for an approval click? *(person)* | Yes, with two or more maintainers. With one, the click adds no second opinion; if you drop it, record that in an ADR |

**P-0:** write the decisions into `docs/adr/` as short ADRs before writing code.

### Versions that worked together

Start from these. Upgrade through Dependabot after Phase 10, not during the build. Read the
release notes before you change a major version.

| Part | Version |
|---|---|
| Java / Spring Boot / Maven | 21 / 4.2.1 / 3.10.3 |
| Node / React / Vite / Vitest / TypeScript | 22.24.0 / 19.3 / 8.4 / 5.1 / 7.1 |
| Playwright for Java, ArchUnit, JaCoCo | 1.66.1, 1.5.1, 0.8.16 |
| Checkstyle, SpotBugs plugin, FindSecBugs, Spotless plugin | 14.5.0, 4.10.5.0, 1.14.0, 3.12.0 |
| Terraform; providers `integrations/github`, `render-oss/render`, `jianyuan/sentry` | 1.17.3; 6.13, 1.9, 0.19 |
| `anthropics/claude-code-action` | v1.0.298 |
| `actions/checkout`, `setup-java`, `upload-artifact`, `create-github-app-token` | v7.0.1, v6.3.0, v7.0.2, v3.5.0 |
| `googleapis/release-please-action`, `docker/build-push-action`, `sigstore/cosign-installer` | v5.0.4, v7.4.0, v4.1.4 |

Pin the actions by commit SHA (P-31).

## 3. Accounts and checks before Phase 1

All accounts are free. The agent must produce [accounts.md](accounts.md)-style instructions with
exact scopes. It must never collect the values itself.

| Account | Produces | Exact scopes / notes |
|---|---|---|
| Claude | `CLAUDE_CODE_OAUTH_TOKEN` | `claude setup-token`; install the Claude GitHub App with `/install-github-app` |
| HCP Terraform | `TF_API_TOKEN`, organization, workspace | Workspace execution mode **Local** |
| GitHub fine-grained PAT, Terraform | `TF_GITHUB_TOKEN` | This repo only: Administration, Environments, Variables, Issues, Contents (read/write) |
| GitHub fine-grained PAT, release | `RELEASE_PLEASE_TOKEN` | This repo only: Contents, Pull requests, Issues (read/write). **P-3** |
| GitHub classic PAT, image pull | `GHCR_READ_TOKEN` | `read:packages` only, used by Render to pull the image (GHCR doesn't accept fine-grained tokens) |
| Render | `RENDER_API_KEY`, `RENDER_OWNER_ID` | Account API key; owner id `usr-…` or `tea-…` |
| Sentry | `SENTRY_AUTH_TOKEN`, organization and team slugs, region | A **personal** token: `project:admin`, `project:read`, `org:read`, `team:read`. **P-6** |
| Sentry (optional) | `SENTRY_READ_TOKEN` | `event:read`, `project:read`, `org:read`, for the ops data-collection step only |
| SonarCloud | GitHub App installation | Import the repo; automatic analysis. When the repo becomes public, also make the project public in SonarCloud (*Administration, Permissions*), or no agent can read its findings (§5.19) |
| GitHub App, gatekeeper (optional) | App ID, `GATEKEEPER_PRIVATE_KEY` | Only for R-GATE. Contents, Pull requests, Issues: write; Actions: write as well before the deploy gate may be `agent`. **No Workflows permission** |

Free-tier limits to plan around. Check them again on the provider's site, because they change:

| Limit | Consequence |
|---|---|
| A free Postgres database [expires 30 days after creation](https://render.com/docs/free). It is then locked, and deleted 14 days later. One per workspace | Put the date in a calendar on day one. Practise the rebuild once (P-41) |
| Free web services sleep after 15 idle minutes | The first request after that takes up to a minute with P-51, and took **about 3 minutes** without it |
| 750 free instance hours a month for the whole workspace | Two services that never sleep would exceed it, so don't add keep-alive pings |
| 512 MB of memory | P-38 |

**Checks the person runs first [+].** `infra/bootstrap.sh --check` makes only read calls and prints
one pass or fail line for each, so a wrong token or slug is found before anything is created:

| Input | Read-only check |
|---|---|
| `gh` login | `gh api repos/<owner>/<repo> --jq .permissions.admin` is `true` |
| `TF_API_TOKEN` | `GET app.terraform.io/api/v2/organizations/<org>/workspaces/<ws>`: `execution-mode` is `local` |
| `RENDER_API_KEY`, `RENDER_OWNER_ID` | `GET api.render.com/v1/owners` lists the owner id |
| `SENTRY_AUTH_TOKEN`, slugs, region | `GET <region host>/api/0/teams/<org>/<team>/` answers 200 |
| `GHCR_READ_TOKEN` | `GET api.github.com/user`: the `X-OAuth-Scopes` header has `read:packages` |
| Tools | `terraform version` is 1.10 or newer; `jq`, `gh`, JDK 21 and Docker are present |

The script passes tokens to `curl` through a config on stdin (`curl -K -`), so they don't show in
the process list, and never prints them.

## 4. Pitfall rules (hard requirements)

Each rule prevents a problem met in the reference build. The section numbers point into
[lessons-learned.md](lessons-learned.md). A rule is met when its **proof** has been run, not when
the code looks right. Where the proof is blank, the normal CI checks and the review cover it.

### 4.1 Platform and governance

| Rule | Requirement | Proof |
|---|---|---|
| **P-1** (§1.1, §1.9) | **Public repo:** a ruleset on the default branch, created by Terraform: pull requests only, no force-push or deletion, linear history, code-owner review, and required checks that must be up to date with `main`. With a single maintainer, admins get a **pull-request-only** bypass, because GitHub never counts an author's own approval. **Private repo on Free:** none of that exists, so add a `Guard main` workflow that opens an incident for any commit not from a merged PR, a `PROD_APPROVERS` actor check, and a staging-first check | A direct push to `main` is refused (or opens an incident), and a PR with a red check shows as blocked |
| **P-1b** (§1.9) | Required check names match the job names exactly. A workflow with a `paths:` filter is never a required check, because it would never report on other PRs | A docs-only PR can be merged |
| **P-2** (§1.2) | Gate 2 requires *every* check green, third-party ones included. Whoever merges reads the check-run annotations (`/check-runs/{id}/annotations`), where SonarCloud lists its findings. The reviewer lists any non-green check as blocking | A PR with a deliberate Sonar finding is reported as blocking |
| **P-3** (§1.3) | Use `RELEASE_PLEASE_TOKEN` for release-please, and an app token or PAT for any automation that must start another workflow. Events made with `GITHUB_TOKEN` start nothing except `workflow_dispatch` and `repository_dispatch` | The release PR's CI starts by itself |
| **P-4** (§1.4) | Every agent workflow checks out with `persist-credentials: false`, so the Claude App token is git's only credential and pushes come from `claude[bot]`, not `github-actions[bot]` | An agent's fix push starts CI without an approval. Break CI on an agent branch on purpose: the CI fixer starts |
| **P-4b** (§1.5) | The mention and CI-fixer agents set `restrict_untrusted_prs: false` only for PRs by `claude[bot]` or `claude/*` branches in this repo, so they can run `./mvnw` and `npm` there. Every other PR keeps the default | The agent's reply on an agent PR reports a real `./mvnw` result |
| **P-4c** (§1.7) | Visibility is changed only through Terraform's `repo_is_public`, never in the GitHub UI | `terraform plan` shows no change |
| **P-37** (§1.8) | No workflow uses `pull_request_target`. GitHub [blocks it by default in public repositories](https://github.blog/changelog/2026-11-02-pull_request_target-blocked-by-default-december-2) since 2026-12-02, and it runs with secrets. To act after a merge, use `push` on `main` with a `paths:` filter and look up the PR from the commit (`/commits/{sha}/pulls`) | A test greps every workflow for it. The post-merge workflow has one real, successful run |

### 4.2 Secrets and bootstrap

| Rule | Requirement | Proof |
|---|---|---|
| **P-5** (§2.1) | Write secrets as `printf '%s' "$value" \| gh secret set NAME`. Never use `--body -`, which stores a literal `-` | After bootstrap, `gh secret list` shows every name **[+]**, and the first workflow that uses each one authenticates |
| **P-6** (§2.3, §2.4) | The Sentry token is a personal token, and the API base URL comes from the region setting | The §3 check |
| **P-7** (§2.2) | Bootstrap reads `${BOOTSTRAP_CONFIG:-$HOME/.config/agentic-sdlc/bootstrap.env}` as KEY=VALUE data. It never sources the file; accepts CRLF, quotes, `export` and trailing comments; ignores unknown keys; and warns if the file is world-readable. Commit a `bootstrap.env.example`; `.gitignore` blocks `bootstrap.env` | A test feeds it CRLF, quoted and hostile (`$(…)`) values |
| **P-8** (§3) | The entry point is `bash infra/bootstrap.sh`; `make bootstrap` is only a wrapper. Before any work, it checks for `gh` (logged in), `terraform` (1.10 or newer), `jq` and bash 4+, and prints install hints | Run it with one tool missing: it stops before the first prompt |
| **P-9** (§3) | Commit `.gitattributes` (`* text=auto`, `*.sh text eol=lf`, `mvnw text eol=lf`, `*.cmd text eol=crlf`) in the very first commit | `git ls-files --eol` |
| **P-10** (§3) | Only Terraform creates labels. Seed demo issues *after* the first apply, and use `import` blocks for anything that already exists | The first apply has no 422 |

### 4.3 Agents

| Rule | Requirement | Proof |
|---|---|---|
| **P-11** (§5.1) | Never set `track_progress` on label- or issue-triggered agent workflows. The job's `if:` is the trigger, and the prompt tells the agent to comment when it starts and finishes | The log has no `Trigger result: false` |
| **P-12** (§5.2) | Every step running `anthropics/claude-code-action` has `id: claude` and two `if: always()` steps after it: one prints `::warning title=Agent tool call denied::…` for every `.permission_denials[]` entry in the `execution_file`; one uploads that file as `agent-transcript-<job>-<attempt>` for 14 days | The first run of each agent has a transcript and zero denials. A green run proves nothing by itself |
| **P-13** (§5.2) | Derive each agent's `--allowedTools` from the commands its instructions name. Rules match how a command **starts**, so give the agent the exact commands, one per call: `git checkout -q -b` was refused where `git checkout -b` is allowed, and the agent gave up | A CI test fails if `.claude/agents/<name>.md` names a command its workflow doesn't allow **[+]** |
| **P-52** (§5.16) | **Every agent job fails when its agent leaves nothing behind**: no comment, no PR and, for the reviewer, no verdict for the current commit. An agent that finds nothing to say must say that: the ops agent ends with `OUTCOME: healthy` or `OUTCOME: reported`. Write one shared check (`.github/actions/agent-finished`), and add it with the first agent, not after the first silent stop | A CI test fails if an agent workflow lacks the check. Run the check against one finished and one abandoned run |
| **P-53** (§5.16) | The reviewer reads a large PR one file at a time. A full diff gets saved to a file that the agent isn't allowed to open | A review of a PR with 30 changed files ends with a verdict |
| **P-14** (§5.3, §5.12) | A workflow that another bot starts lists that bot in `allowed_bots`: `claude[bot],github-actions[bot]` for review, the gatekeeper app for the agents it hands work to. The job's `if:` keeps the trust filter | A bot-started run gets past "non-human actor" |
| **P-15** (§5.4) | Agent workflow changes land in their own PR, first. If the action says the "workflow file differs from the default branch", update the PR branch from `main` | |
| **P-16** (§5.5) | Every agent run ends with exactly one comment, even if it changed nothing. The CI fixer classifies infrastructure failures (registry, rate limit, network, runner) and reports them instead of changing code | Each agent's first run |
| **P-17** (§5.6) | Turn on `AGENTS_ENABLED` *before* seeding issues. Triage has a `workflow_dispatch` input `issue` for catch-up runs. It accepts issues by people with write access and by the project's own agents (`claude[bot]`, also in `allowed_bots`), because the ops agent opens issues too. It ignores everyone else | Every seeded issue is triaged, and so is the first one the ops agent opens |
| **P-18** (§5.8) | Even urgent fixes get a spec PR first | |
| **P-42** (§5.9) | **Agents never get Docker.** It would give them the runner, which also holds their credentials. Work that needs a container or a measurement is split: the agent writes the script, and a CI job with no secrets and a read-only token runs it on the PR and prints the numbers. The spec says so before the implementer starts | The implementer opens a PR for a measurement task instead of stopping. The same goes for shell scripts it writes but may not run: its instructions say to open the PR and let CI run their tests |
| **P-43** (§5.10) | Every spec lists, by path, what the implementer may write and what the maintainer must do (`.github/`, `.claude/`, `infra/`, `config/`). A maintainer part that must land first is named as such | Spec template; reviewer checks it |
| **P-44** (§5.11) | **A script's unit test does not prove its workflow.** Each new workflow gets three checks: a static test of its trigger, permissions and inputs; a test that every variable a script needs is passed in; and one real run on its real event before other work depends on it. Composite actions can't read `vars`, so callers pass them as inputs. A check that cannot do its work (missing or non-executable script) fails; it never skips and shows green. CI finds gate tests by pattern, not from a list, because agents can't edit the list | The PR that adds a workflow links a real run, or says "not proven yet" and names the event that will prove it |
| **P-45** (§5.13) | One writer per branch at a time. The CI fixer pushes to `claude/*` branches when CI fails, so a person or another session fetches before pushing, and keeps one fix rather than merging two. The mention agent may push a new branch without a PR; someone opens it | |
| **P-55** (§5.17) | **Scripts that read GitHub are run against the real repository before they merge**, read-only, besides their tests with a fake `gh`. Read every list to its last page: the head of `main` collects a check run for each skipped job in the repository and passes 100 within minutes | The PR shows the script's real output |
| **P-56** (§5.18) | **No script pipes into `grep -q`.** With `pipefail`, a match is sometimes reported as a failure. Use `grep -q … <<<"$(command)"` | `test-no-early-exit-pipes.sh` |
| **P-57** (§5.19) | **From the first commit:** no password in a compose file, not even a local one (generate it into an ignored `.env`); `npm ci --ignore-scripts`; workflow permissions per job, not per workflow | SonarCloud is green on `main`, not only on pull requests |
| **P-58** (§5.20) | **Nothing important depends on a schedule alone.** GitHub starts scheduled runs hours late, or drops them. Use an event as the main trigger | The schedule has fired once, or the docs say it hasn't |
| **P-59** (§5.21) | **No value that belongs to one owner is hidden in the code**: usernames in CODEOWNERS, app IDs and logins, image labels. List them in the accounts guide, or make them bootstrap inputs **[+]** | Search the repo for the owner's name and app ID; each hit is in the list |
| **P-60** (§5.21) | Every few merges, compare **all** documents with the code, and record the commit checked at the top of this file. A docs agent that sees one pull request at a time misses what others made untrue | The "Last checked" commit is recent |
| **P-61** (§5.23) | **The spec-writer and reviewer look for missing criteria, not only at written ones**: what is shown after every action that changes it, after a reload and after an error. The reviewer also asks whether each test would fail without the feature | The review has a table with every action, what is shown afterwards and the test that says so. For an error, it also says what the user would believe. Instructions without a table weren't enough: the first review with them skimmed the screen |
| **P-62** (§5.24) | **Agents run no background commands** (`CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1`, `BASH_DEFAULT_TIMEOUT_MS=900000`), and an agent that can push fails when it leaves uncommitted or unpushed work in the folders it writes to | `test-agent-finished.sh` runs each workflow's check against a real Git repository |
| **P-63** (§5.25) | A pull request that changes `agent-review.yml` gets no agent review: the action refuses a workflow that differs from `main`. A person reviews it and records what they tried | The PR has a comment with that check |
| **P-64** (§5.26) | The implementer's instructions say that duplicated test code counts: cases that differ only in data are one table of cases, shared set-up is a helper | SonarCloud's duplication check passes on the first push |
| **P-65** (§5.27) | Before merging a change to a screen, a person looks at it in a real browser at 390 px and 1000 px wide, with every new state open. Vitest doesn't lay out the page, and an agent's review only reads the code | A Playwright test checks that the page isn't wider than the window. Screenshots of every new state have been looked at: gaps and colours don't show in a width |
| **P-66** (§5.28) | A spec asks agents only for checks that they can run. Checks that need Docker or a browser belong to CI or the maintainer | At Gate 1, every check has someone who can do it |
| **P-67** (§5.29) | Browser tests written by an agent run for the first time in CI. Plan one round of fixes, read what the CI fixer changed, and run a new test against the version before the change | The new test fails on the old version and passes on the new one |
| **P-68** (§5.30) | The spec's test plan is part of the work: the implementer writes every test in it, and the reviewer blocks when one is missing or doesn't do what its name says | The PR has no list of missing tests |
| **P-69** (§5.31) | The UI commands for agents include the build, because the test runner doesn't check types. Every command in `CLAUDE.md` and the agents' instructions has the form that the allow lists accept (`npm --prefix web …`, not `cd web && …`) | A type error in a test file fails before the push |
| **P-70** (§5.32) | A spec for a screen says what happens to text that is typed but not added, and to a new or changed item that the current filter hides | Each has a criterion. If the value isn't kept, it gives the exact message |
| **P-71** (§5.33) | Jobs that need different Maven dependencies don't share a cache key: the first job to finish saves the cache, and the others never add theirs | The log of a second run shows that the browser test job restored its own cache |
| **P-72** (§5.34) | The type in a PR title sets the version, so the implementer uses `fix` for anything that worked wrongly, and Gate 2 checks the title | The release PR of a bug fix raises only the last number |
| **P-73** (§5.35) | The agents don't review Dependabot PRs, so a person compares scripts, action commits and package addresses with their official source before the merge. A CI test fails when a file is stored with Windows line endings | The first Dependabot PR has a note of what was compared; the test fails on a file committed with CRLF |
| **P-46** (§5.15) | A spec is approved when it is on `main`. The template's status says that, and agents don't stop at the word "Draft" | |
| **P-24c** (§5.5c) | Every agent that pushes first runs the full checks for what it changed (lint, tests, at least the affected module's `verify`) | |

### 4.4 Build and test

| Rule | Requirement | Proof |
|---|---|---|
| **P-19** (§4) | frontend-maven-plugin binds Node install and `npm ci` to `initialize` | `./mvnw verify` on a clean clone |
| **P-20** (§4) | Integration tests are named `*IntegrationTest` so Surefire runs them, unless failsafe is configured on purpose | The test count goes up when one is added |
| **P-21** (§4) | ArchUnit rules use fully qualified project packages (`com.example.taskflow.persistence..`), never `..persistence..` | |
| **P-22** (§4) | Domain objects validate in static factories, not constructors (SpotBugs `CT_CONSTRUCTOR_THROW`) | |
| **P-23** (§1.6) | Container images come from ECR Public (`public.ecr.aws/docker/library/...`) through a `BASE_IMAGE` build argument, and **every** place that pulls one falls back to the same official image on Docker Hub: e2e, the container checks and the release build. Shared runner IPs hit "Data limit exceeded" often, so plan the fallback from the start. An image that only one registry has (actionlint) gets a retry | Point the ECR name at a missing tag on a branch: the job passes with a warning |
| **P-54** (§1.10) | Never write "close", "fix" or "resolve" before an issue number in a PR description unless the merge should close it. GitHub ignores the "not" in "does not close #78". For a part of a larger issue, write "Part of #78" | After merging a partial PR, its issue is still open |
| **P-24** (§4) | UI tests wait on conditions (`waitFor`, `findBy…`), never on sleeps. A flaky test is a bug report: ours was a real race | |
| **P-24b** (§4) | MockMvc tests pass query values with `.param(...)`, never pre-encoded in the URL string. User text that reaches a request URL in the UI is guarded by a validating regex that throws, then encoded (SonarCloud's request-forgery rule) | |
| **P-24d** (§4) | Text limits count **code points** in the UI, the API and the database. `@Size` and JavaScript's `length` count UTF-16 units, so the layers disagree on emoji | A boundary test with emoji on both sides |
| **P-40** (§1.6) | Re-run a failed job **once**, and only for a clearly temporary cause such as a registry limit or a network error. If the same cause returns in another job, fix it for good instead | |
| **P-47** (§9.2) | Bash runs with `set -euo pipefail`, following P-56. shellcheck runs in CI from the first script | |
| **P-48** (§9.2) | Load scripts reuse connections. One connection per request runs out of local ports after about 28,000 requests and looks like an app failure | The load run answers every request |

### 4.5 Hosting and deploy

| Rule | Requirement | Proof |
|---|---|---|
| **P-25** (§6.1) | First-run order: **1.** release an image; **2.** bootstrap creates the Render services; **3.** deploy. Bootstrap checks whether the image exists and, if not, skips the services with a notice **[+]** | The first bootstrap ends without an error |
| **P-26** (§6.2, §6.8) | Each Render web service gets its env vars from a `terraform_data` hash, with `lifecycle { replace_triggered_by = [terraform_data.app_config[each.key]] }`, because the free tier refuses in-place updates. **A replaced service gets a new URL and starts on the `latest` image**, so redeploy the current version after every config change. Terraform writes service IDs and URLs to Actions variables; nothing hard-codes a URL | Change one env var: the plan replaces the service, and a redeploy restores the right version |
| **P-27** (§6.3) | JDBC host, database and user are parsed with `regex()` from `connection_info.internal_connection_string`. Render may not use the names you asked for | The app starts |
| **P-28** (§6.4) | The deploy script handles `202` with an empty body by finding the deploy by image digest. All `jq` access is null-safe. It gives up after 15 minutes; a normal deploy takes about one (§7.10) | A test against a fake API |
| **P-29** (§6.5, §7.1, §7.7) | Smoke tests retry readiness for up to 5 minutes (cold start), then the version for up to 3 minutes (traffic switch-over), then require the **full** `/actuator/health` to say UP within 10 s, and read one API route and the UI. They write nothing | Fakes cover: slow start, old version then new, never switches, full health hanging |
| **P-30** (§7.2) | The production gate checks a staging deployment's status *history*: `any(.[]; .state == "success")`, because later deployments turn earlier ones `inactive` | |
| **P-31** (§7.5) | Pin every action to a full commit SHA, with the version in a comment. For annotated tags, use the peeled commit (`^{}`) | |
| **P-38** (§6.6) | **Size the JVM for the container.** Percentage-based heap (`MaxRAMPercentage=75`) leaves too little for the rest of the JVM in 512 MB. In `JAVA_TOOL_OPTIONS`: `-Xmx176m -XX:MaxMetaspaceSize=160m -XX:ReservedCodeCacheSize=48m -XX:MaxDirectMemorySize=32m -Xss512k -XX:+ExitOnOutOfMemoryError`. With 60 threads the caps sum to 446 MB. Operators add options with `JDK_JAVA_OPTIONS`; setting `JAVA_TOOL_OPTIONS` replaces the image's flags. The OTel agent needs `-XX:MaxMetaspaceSize=192m` and about 85 MB more | A CI job runs the real image with `--memory=512m` under load: no OOM kill, peak at most 460 MB, at most 60 threads. Measure again if the stack differs |
| **P-51** (§6.5) | **Make the cold start short from the first image.** Run the extracted jar (`-Djarmode=tools extract`, no launcher). Build an AppCDS archive in a build stage by running the app once (`-XX:ArchiveClassesAtExit`, `-Dspring.context.exit=onRefresh`, a throwaway Postgres inside that stage), and use it with `-XX:SharedArchiveFile` and `-Xshare:auto`, never `:on`. Add `-XX:TieredStopAtLevel=1` on the free tier only: it lowers peak throughput | A CI job starts the old and new image at `--cpus=0.1` and prints both times. A test finds "Mapped dynamic region" in the JVM's `-Xlog:cds` output, because the JDK's own archive also logs "mapped" |
| **P-39** (§7.6) | `deploy.yml` has a read-only `preflight` job, before the job that holds the environment: version format (`v1.2.3`), approver, tag exists, passed staging, image exists. The deploy job repeats the checks. The `environment` input has no production default **[+]** | A request for `0.13.0` fails before anyone is asked to approve |
| **P-41** (§6.7) | One free Postgres, one schema per environment (`DB_SCHEMA`), and a runbook for the 30-day expiry. An expired database still exists, locked, for 14 days, and a workspace may have only one free database, so a plain apply is not enough: replace it (`bash infra/bootstrap.sh -replace='module.render.render_postgres.db'`), then redeploy both environments. The data is gone | Practise it once in Phase 8 |
| **P-49** (§7.7) | Every wait has a limit: Hikari `connection-timeout: 5000`, `validation-timeout: 2000`, and a pgjdbc `socketTimeout` of 8 seconds. A dead database then gives `DOWN`, not a hang | An integration test pauses the database container and expects 503 within 10 s |

### 4.6 Terraform

| Rule | Requirement | Proof |
|---|---|---|
| **P-32** (§8) | Every module has `versions.tf` with `required_providers`. List variables are built as JSON with `jq -c`. Dispatched runs plan with `apply=false` by default; merging `infra/**` to `main` applies. Say that in the guide, and read every plan line, not just the ones you meant to change | A plan on `main` shows no changes |

### 4.7 Security and operations

| Rule | Requirement | Proof |
|---|---|---|
| **P-33** (§9) | LLM agents never receive cloud or observability tokens. Deterministic steps fetch the data, and agents read the files | |
| **P-34** (§9) | Scanner false positives get inline ignores with a justification. Scanners are never disabled. Gitleaks jobs get `pull-requests: read` | |
| **P-35** (§6.5, §9.1) | **Probe in an order that can't mislead.** The ops check calls `/actuator/info` first with a 240 s limit, which wakes a sleeping instance and times the wake-up. Then it calls `/actuator/health`, then each health component alone (15 s each), and records the seconds. Both environments run in parallel. Calling health first with a 90 s limit looked exactly like a hanging health check and caused two false incidents | Run it after 30 idle minutes: `info` is slow, everything after it is fast |
| **P-50** (§9.1) | An incident issue separates what was measured from what is guessed. It is closed only on evidence, and an unexplained cause stays written down as unexplained | |

### 4.8 Building-agent environment

| Rule | Requirement |
|---|---|
| **P-36** (§10) | If the building agent's network is restricted: use GitHub REST, not GraphQL (dispatch with `gh api -X POST repos/O/R/actions/workflows/F/dispatches`); validate Terraform against a local provider mirror; read hosting state through Actions logs and SonarCloud through check-run annotations; and hand local-only steps to the person as copy-paste commands, naming the shell |

---

## 5. Functional requirements: the product

Build only R-APP-1 to R-APP-7 in Phase 2. **Everything in R-APP-8 and R-APP-9 is the demo backlog:**
seed it as issues and let the agents build it through the gates in Phase 10. That proves the
lifecycle with real work and keeps the hand-built part small.

| ID | Requirement | Acceptance |
|---|---|---|
| R-APP-1 | REST API `/api/tasks`: list (optional `status` filter), get, create, change status (`PUT /{id}/status`), delete | `@WebMvcTest` per endpoint; OpenAPI at `/v3/api-docs` |
| R-APP-2 | Task: id (UUID), title (1–200 characters), description, status TODO/IN_PROGRESS/DONE, created/updated, `@Version` | Domain unit tests; invalid input gives a 400 ProblemDetail |
| R-APP-3 | Errors are RFC 9457 `ProblemDetail`: 404 for not found, 400 for invalid input, **409 for an optimistic-lock or unique-key conflict** (flush inside the service method, so the violation is caught there), with fixed, non-leaking messages | `@WebMvcTest` for each mapping; one two-thread Testcontainers test |
| R-APP-4 | PostgreSQL 16 with a Flyway migration per schema change. Applied migrations are never edited | A Testcontainers integration test per persistence path |
| R-APP-5 | The UI lists, creates, changes status and deletes tasks, and shows load and error states. Task ids are validated as UUIDs before building request URLs. A response that arrives late never overwrites or duplicates newer state | Vitest and Testing Library, including a create that finishes before the first list; one Playwright journey |
| R-APP-6 | Actuator: `health` (component names shown, details hidden), `health/readiness`, `health/liveness` and `info` with `build.version`. JSON logs. A `Clock` is injected | The smoke test reads `build.version` |
| R-APP-7 | Layers: web → application → domain ← persistence. Entities never leave web. Constructor injection only. No `System.out` | An ArchUnit test |
| R-APP-8 | *(backlog)* `POST /api/tasks` is limited per client to 30 a minute (`TASKFLOW_CREATE_LIMIT_PER_MINUTE`, minimum 1). Over the limit gives a 429 `ProblemDetail` with `Retry-After`. The client is the remote address. The rightmost `X-Forwarded-For` entry is used only when `TASKFLOW_TRUST_PROXY=true`, which Render needs (set through `infra/`; otherwise all users share one limit). At most `TASKFLOW_RATE_LIMIT_MAX_CLIENTS` (default 10000) clients are tracked. Match the route the way the framework does: a path trick such as `;x=1` must not avoid the limit | Filter and limiter unit tests; a Testcontainers integration test |
| R-APP-9 | *(backlog, one issue each, in this order)* **Due dates** with an overdue flag. **Search** `q` over title and description: case-insensitive, `%` and `_` literal, max 100 code points after trimming, else 400. **Status history** `GET /{id}/history`, oldest first; setting the same status records nothing. **Tags** on tasks: max 10, 1–30 code points, unique ignoring case, 409 on a concurrent create. **Filter by tag**: repeated `tag` values, OR between tags, AND with other filters. **Manage tags** `/api/tags`: list with counts, rename, delete. **Tag colours**: 8 fixed colours with at least 4.5:1 contrast. **Tag autocomplete** `?prefix=`. **Assignee**: 1–40 code points, filterable, blank means unassigned. **Sort** `sort=NEWEST\|DUE_DATE`: newest first by default, tasks without a due date last, unknown value 400. **Edit** title and description `PUT /{id}`: the body carries the `version` the user saw, 409 if the task has changed since, and the form keeps the typed text. **Ask before deleting** a task, in the page and not in a pop-up: nothing else can be pressed on it while the delete runs, a 404 counts as deleted, and an error names the task. **A failed create** keeps the typed text; if only the list refresh fails, the message says that the task was created. **Fits the window**: no sideways scrolling at 390 px or 1000 px. **Filter by status** in the page: a task that the filters hide after creating or moving it is announced, and after a failed request the control goes back to the status of the list on screen. **Edit tags** of a task in its own form: one form open at a time, and text that is typed but not added blocks the save with a message, there and in the form for a new task | Each has its own spec; the reference specs are in `specs/001` to `specs/019` and `specs/025` to `specs/032` |

## 6. Requirements: the delivery system

### 6.1 Repository and conventions

| ID | Requirement |
|---|---|
| R-REPO-1 | Layout: `app/`, `web/`, `e2e/` (Maven modules), `deploy/`, `infra/`, `specs/`, `docs/{guides,runbooks,adr,architecture,word}`, `tools/`, `.claude/`, `.github/` |
| R-REPO-2 | `CLAUDE.md` has the golden rules (no spec, no code; never push to `main`, merge or deploy; never weaken a gate; don't touch guardrail paths; no secrets; stay in scope; hand off after 3 failures), the stack, commands, architecture, testing expectations and the definition of done |
| R-REPO-3 | `AGENTS.md` lists each agent's trigger, what it does and what it may not do, plus the human gates, guardrail layers and escalation |
| R-REPO-4 | `specs/000-template.md`: Problem, Acceptance criteria in Given/When/Then, Design (with "agent may write" and "maintainer implements" lists, P-43), Test plan (with who can run each test, P-42), Out of scope, Risks. Header `\| Issue \| #N \|` |
| R-REPO-5 | Conventional Commits; PR title = squash commit; PR template with What & why, verification, risk and authorship; CODEOWNERS; issue forms that add `needs-triage` |

### 6.2 Deterministic gates (CI)

| ID | Requirement | Acceptance |
|---|---|---|
| R-CI-1 | `./mvnw verify` is the single definition of green: Spotless (google-java-format), Checkstyle, SpotBugs + FindSecBugs, JaCoCo ≥ 80% lines, ArchUnit, unit, WebMvc and Testcontainers tests, plus the UI's Vitest, oxlint and Prettier | It runs on every PR and push |
| R-CI-2 | End-to-end: Playwright for Java against the packaged app and Postgres | A CI job with its own Maven cache (P-71); P-23 fallback |
| R-CI-3 | Security workflow: Gitleaks, Semgrep, OSV-Scanner, Trivy (filesystem and IaC), on PRs, `main` and weekly | P-34 |
| R-CI-4 | PR checks: Conventional PR title, actionlint, a small-batch check (aim for under 400 changed lines; warn above 600) | |
| R-CI-5 | Tests for every guard and deploy script run in CI: hooks, preflight, gates. Each is **mutation-tested once**: break the rule on purpose and see the test fail | 30+ hook cases |
| R-CI-6 | Dependabot for Maven, npm, Actions, Docker and Terraform | P-73 |
| R-CI-7 | A container job runs the real image at the hosting memory limit (P-38). Keep it non-required until it has been stable for a few weeks | Peak memory and thread count in the log |
| R-CI-8 | A cold-start job, on PRs that change the image or startup configuration, measures before and after at 0.5 and 0.1 CPU. No secrets, read-only token, not required | Medians in the job summary |

### 6.3 Agents

| ID | Agent | Trigger | Must | Must not |
|---|---|---|---|---|
| R-AGT-1 | triage | issue opened by a trusted author or the ops agent; `workflow_dispatch(issue)` | label `type:*` and `size:*`, find duplicates, ask at most 3 questions, remove `needs-triage`, propose splits for L, flag human-owned paths | write code, close issues, add `agent:*` |
| R-AGT-2 | spec-writer | label `agent:spec` | branch `claude/<n>-spec-<slug>`, write `specs/NNN-*.md` from the template, open a PR saying "merging approves the spec" | touch `app/`, `web/` |
| R-AGT-3 | implementer | label `agent:implement` | find the merged spec, work test-first, get `./mvnw verify` green, open a PR with `Closes #n` and AC→test mapping, label `agent-authored`; draft PR plus `needs-human` after 3 failed attempts | merge, push to `main`, edit guardrail paths, invent a measurement |
| R-AGT-4 | reviewer (+ test-engineer, security-reviewer) | PR opened or updated by a trusted author or `claude[bot]`, not a draft | one sticky summary: verdict ✅/⚠️/❌, an AC coverage table, items tagged `[blocking]`/`[suggestion]`/`[question]`, any non-green check (P-2), and a last line `<!-- review-verdict: approve\|changes\|block; blocking: N; sha: <head> -->` | approve or merge |
| R-AGT-5 | mention | `@claude` in a comment or review by a trusted author | do the requested change on the PR branch and report | act on untrusted authors |
| R-AGT-6 | ci-fixer | `workflow_run` CI failed on `claude/*` | fix the root cause (at most 3 attempts, then `needs-human`), classify infrastructure failures (P-16) | skip or weaken checks |
| R-AGT-7 | release-notes | release-please PR | human-readable notes | deploy |
| R-AGT-8 | docs-writer | PR merged | a docs PR if behaviour changed, otherwise a comment saying why not | change code |
| R-AGT-9 | ops-investigator | daily schedule, `workflow_dispatch(question)` | read data a deterministic step collected (P-33, P-35), file reproducible bug issues (P-50) | restart, roll back, change infra |
| R-AGT-10 | metrics | weekly | an issue reporting lead time, agent run counts, CI pass rate, change failure rate, and runs with tool denials counted separately | |

Shared requirements for every agent:
- **R-AGT-11:** pinned `anthropics/claude-code-action`, `claude_code_oauth_token`, `--agent <name>`,
  a minimal `--allowedTools`, and minimal job `permissions:`.
- **R-AGT-12:** the rules in §4.3 apply.
- **R-AGT-13:** the kill switch `vars.AGENTS_ENABLED == 'true'` is in every agent job's `if:`,
  and in every gate that can act, the deploy gate included **[+]** (§5.22).
- **R-AGT-14:** guard hooks in `.claude/hooks/` block:
  - edits to `.github/`, `.claude/`, `infra/`, `config/`, `CLAUDE.md` and `AGENTS.md`;
  - secrets in files;
  - `git push` to `main` and force pushes;
  - `gh pr merge` and `gh pr review --approve`;
  - `terraform apply` and `terraform destroy`.

  `.claude/settings.json` has matching deny rules.
- **R-AGT-15:** agent reviews are advice. Whoever holds Gate 2 checks the claims against the code: in the
  reference build, reviews both missed a real rate-limit bypass and reported correct code as wrong.

### 6.4 Release and deploy

| ID | Requirement | Acceptance |
|---|---|---|
| R-REL-1 | release-please (P-3) keeps a release PR. Merging it tags `vX.Y.Z` and updates `CHANGELOG.md` and the pom versions. Each commit type visible in its config opens a release PR, `docs` included; don't ship one that holds only documentation (§7.4) | |
| R-REL-2 | The release job builds the image (non-root user, OTel agent downloaded with a checksum; P-23) and pushes it to GHCR. It checks that it has a `sha256:` digest, signs the image with cosign (keyless) and attaches an SBOM | `cosign verify` in the deploy job |
| R-REL-3 | Staging deploys automatically after a release | Smoke test passes (P-29) |
| R-DEP-1 | `deploy.yml` (`workflow_dispatch`: environment, version): preflight (P-39), resolve the tag to a digest, verify the signature, check P-1/P-30 for production, deploy by digest (P-28), record a GitHub deployment, smoke test | |
| R-DEP-2 | A failed production smoke test rolls back **in the same run**, to the newest other version whose deployment history contains `success`, and opens an `incident` issue that states the result. By hand, rollback = deploy the previous version. The deploy job's timeout is longer than the deploy wait plus the smoke test: a timeout cancels the smoke test instead of failing it, and nothing rolls back. Every workflow that calls `deploy.yml` must grant the rollback job's permissions, even for staging, or GitHub refuses to start it. The rollback chooses its target from deployment records, so each record's description is the version | A staging drill runs the same rollback workflow: the older version is live, passes its smoke test, and the drill issue is opened and closed. The job in `deploy.yml` that calls it runs only after a real failure, so a text check covers it; say so |

### 6.5 Infrastructure as code

| ID | Requirement |
|---|---|
| R-IAC-1 | `infra/` root with `modules/github` (repo settings, ruleset, labels, variables, environments), `modules/render` (one Postgres instance and two web services; P-25 to P-27, P-41) and `modules/sentry` (project, client key; P-6, using `dsn["public"]`) |
| R-IAC-2 | `iac.yml`: fmt, validate and tflint; plan on PRs; apply on push to `main` for `infra/**` only when the actor is in `PROD_APPROVERS`; `workflow_dispatch(apply=false)` checks for drift. One run at a time |
| R-IAC-3 | `infra/bootstrap.sh`: the one-time laptop run (P-5, P-7, P-8, P-10), using the same settings as `iac.yml` so a laptop run changes nothing by surprise **[+]**, passing `"$@"` to `terraform plan` so `-replace` works, and `--check` for the §3 checks |
| R-IAC-4 | `require_environment_approval` (default `true`) controls the reviewers on `production` and `infrastructure` (D-13). When `false`, the `PROD_APPROVERS`, staging-first and signature checks still apply |

### 6.6 Observability

| ID | Requirement |
|---|---|
| R-OBS-1 | Sentry Java SDK, with the DSN from Terraform passed in as an environment variable; the release is set to the app version |
| R-OBS-2 | OpenTelemetry Java agent in the image, off unless an endpoint is configured. Terraform sets the larger metaspace cap with it (P-38) |
| R-OBS-3 | `tools/ops/collect.sh` gathers health with timings (P-35), trying again for 6 minutes on a 502 from a sleeping service (§6.5), Sentry issues, recent deploys and **failed checks on `main`** (§5.19) into files for the ops agent (P-33) |

### 6.7 Documentation

| ID | Requirement |
|---|---|
| R-DOC-1 | Guides: ecosystem overview, accounts, developer guide, agent playbook, governance, IaC guide, observability, JVM memory, metrics, rollout, demo script, lessons learned |
| R-DOC-2 | Runbooks: deploy, rollback, incident, rotate tokens, agents kill switch, rebuild infra (with the database expiry) |
| R-DOC-3 | ADRs for every decision in §2 and for P-1, P-26 and signed-by-digest deploys |
| R-DOC-4 | Colour Mermaid diagrams (legend, ecosystem, change lifecycle, CI/CD, guardrails, IaC), rendered to SVG and PNG |
| R-DOC-5 | `tools/docs/build-word.sh` builds a `.docx` for each Markdown doc, plus one combined handbook (pandoc; landscape sections for wide diagrams). Commit only `.docx` files whose content changed |

### 6.8 Optional: agent-held gates

Leave this out until the demo loop has run for a few weeks. People hold all three gates by default.

| ID | Requirement |
|---|---|
| R-GATE-1 | A Terraform variable `gate_mode` with three values: `human` (people decide), `shadow` (people decide, and the agent records what it would have done) and `agent`. Optional overrides per gate. A missing or invalid value means `human`. Changing it is always a person's Terraform change |
| R-GATE-2 | The decider is a **separate GitHub App**, never the app that writes code. Its login comes from the token step's `app-slug`. The deploy workflow must not hold the app's key, so there the login is a Terraform variable that `gatekeeper-check.yml` compares with the app. Only the job that acts gets its write token, and it has no Workflows permission |
| R-GATE-3 | A read-only gatekeeper agent only answers `approve`, `request-changes` or `escalate` for a given head SHA. A script acts on the answer, and merges with that SHA so a later push is refused |
| R-GATE-4 | A deterministic policy runs first: all required checks green, a review verdict on the head SHA with no blocking items, linked issue and spec, size, no human-owned path (**including the gate scripts themselves**, or an agent could loosen the rules that judge it), no `security` or `needs-human` label, no destructive migration, daily cap. A fact that can't be read means **escalate**, never pass |
| R-GATE-5 | Daily caps (5 merges, 2 production deploys) count real events. Prove each limit by reaching it in a test: ours first read a hard-coded 0, so it could never trigger |
| R-GATE-6 | The ruleset bypass for the app exists only while the spec or merge gate is in `agent` mode, and only through pull requests |
| R-GATE-7 | After a spec PR merges, in every mode, `agent:implement` is added to its issue with the app's token (P-3, P-14, P-37). A merge whose PR can't be found fails loudly. Without the app, a person adds the label |
| R-GATE-8 | Move one gate at a time from `human` to `shadow` to `agent`, on measured agreement |
| R-GATE-9 | A circuit breaker: while an issue labelled `autonomy-paused` is open, or can't be read, every gate is `human`. **Every** check that asks for the mode goes through it, including the one that lets the app start a production deploy; ours first read the raw flag there. It opens by itself after a rollback of a deploy the app started, when `main` goes red after the app's merge, and after two reverts in 7 days. A person closes it, and evidence from before that never opens it again. A job that can't read the facts fails |

## 7. Phases and exit criteria

Each phase ends with the listed verification, shown to the person. Don't start the next phase with
a failed or skipped check.

| Phase | Builds | Verification (all must pass) |
|---|---|---|
| 0. Decide | §2 inputs, ADRs, a proposal doc for the person to review | The person approves the proposal; the §3 accounts exist |
| 1. Skeleton | P-9, repo layout, CLAUDE.md, AGENTS.md, spec template | The first commit includes `.gitattributes` |
| 2. Product + gates | R-APP-1 to R-APP-7, R-CI-1/2, P-19 to P-24d, P-49 | `./mvnw verify` green on a clean clone; e2e green; coverage ≥ 80% |
| 3. CI + security | R-CI-3 to R-CI-8, P-23, P-31, P-34, P-37, P-38, P-47, P-51 | All workflows green on `main`; actionlint and shellcheck clean; the container job reports its peak memory |
| 4. IaC | R-IAC-*, P-32, the ruleset (P-1) | `terraform validate` and tflint clean; bootstrap tested with fake `gh` and `terraform` |
| 5. Release + deploy | R-REL-*, R-DEP-*, deploy scripts | `render-deploy.sh`, `smoke-test.sh` and `preflight.sh` tested against fakes, covering 202-without-body, old-version-then-new, never-switches and a bad version |
| 6. Person's bootstrap | The person runs `--check`, then bootstrap | Every check passes; secrets present; labels and ruleset created by Terraform; services skipped until an image exists (P-25); a direct push to `main` is refused |
| 7. Agents + guardrails | R-AGT-*, hooks and hook tests, P-11 to P-18, P-42 to P-46, P-52, P-53 | Hook tests pass. **Each agent runs once, on its real event,** on a throwaway issue or PR, with zero denial warnings and one final comment. The CI fixer starts on a branch broken on purpose |
| 8. First release | Merge the release PR; re-run bootstrap; deploy staging, then production | Both smoke tests pass; the production gate refused an unstaged version (P-30); one rollback and one database rebuild practised (P-41); the expiry date is in the person's calendar |
| 9. Docs | R-DOC-* | Every doc has a `.docx`; the handbook builds |
| 10. Demo loop | Turn agents on (P-17), seed the R-APP-8/9 backlog, run one issue through all three gates | An issue closed by an agent PR, released and in production; metrics issue posted; the ops check is run once after 30 idle minutes (P-35) |
| 11. Optional | R-GATE-* | Shadow mode for at least two weeks before any gate is set to `agent` |

Agents come after bootstrap because they need its secrets, labels and variables: they can't be
proven on their real events before that.

## 8. If something fails, check this first

| Symptom | Most likely cause | Rule |
|---|---|---|
| A workflow shows `startup_failure` with no jobs | `pull_request_target` in a public repo, invalid workflow syntax, or a caller that doesn't grant the permissions a called workflow's jobs ask for | P-37, R-DEP-2 |
| An agent run is green but nothing happened | A denied command, or tag mode | P-11, P-12, P-52 |
| CI on an agent's push shows `action_required` or never starts | The push used `GITHUB_TOKEN` | P-4 |
| "non-human actor" | The bot isn't in `allowed_bots` | P-14 |
| "workflow file differs from the default branch" | The PR branch is behind `main` | P-15 |
| `***` in a log where a dash should be; 401 from every service | A secret holds a literal `-` | P-5 |
| "Data limit exceeded", 429 on an image pull | Registry limit on a shared runner IP | P-23 |
| "No plugin found for prefix …" from Maven | Maven Central answered 429; the real cause is in the warnings above the error | P-40 |
| An issue closed although work remains | A closing keyword in a merged PR's description | P-54 |
| "unable to fetch image" on apply | No release yet | P-25 |
| "maintenance mode can only be configured…" | In-place update of a free Render service | P-26 |
| The wrong version runs after an infra change | The replaced service started on `latest` | P-26 |
| Health times out, but info answers | A cold start, probed in the wrong order | P-35 |
| The first request takes minutes | A cold start without the class-data archive, or the archive is missing from the image. Up to a minute is normal | P-51, P-35 |
| The app restarts under load | Memory over 512 MB | P-38 |
| Everything fails about a month after setup | The free database expired | P-41 |
| A script fails at random in CI | `… \| grep -q` with `pipefail` | P-56 |
| SonarCloud says "Project doesn't exist" | The project is still private there | P-57 |
| A deploy stays at `update_in_progress` until it times out | Render. The old version keeps serving. Check it, retry once, then read Render's deploy log | P-28, P-40 |
| A sleeping site answers 502 for a minute or more | Render, before the service wakes. Try again for 6 minutes before calling it an outage | R-OBS-3 |
| A scheduled workflow never runs, or runs hours late | GitHub starts schedules late | P-58 |
| *Spec merged* fails after a spec merge | No gatekeeper app, or its key or ID is wrong. Add `agent:implement` by hand | P-59 |

Re-run a failed job once at most (P-40). A second failure needs a diagnosis.

## 9. Definition of done

- [ ] Every R-requirement is met, and every P-rule's proof was run or has a written reason in an
      ADR. (R-GATE is optional.)
- [ ] One full demo loop completed (Phase 10), with transcripts kept and zero unexplained denial
      warnings.
- [ ] Every workflow has at least one successful run on its real event.
- [ ] On `main`, CI, Security, Release and IaC (plan, no drift) are green, and so is Guard main if
      the repo is private.
- [ ] The person can rotate any token by following `docs/runbooks/rotate-tokens.md` alone, and has
      the token and database expiry dates in a calendar.
- [ ] If the repo started private, making it public is a checklist: change `repo_is_public`, check
      that the ruleset is active, set `GUARD_MAIN_ENABLED=false`, re-check SonarCloud and secret
      scanning, and search for `pull_request_target`.

## 10. What this spec does not prove

- **Nobody has rebuilt the setup from this file alone yet.** Its rules come from problems met while
  building and running the reference repository. The items marked **[+]** are new, and untested there.
- **Agent mode for the gates has never run live** in the reference repository. Its scripts are
  tested, but every gate there is `human`. The circuit breaker has never opened a real issue.
- **`bootstrap.sh --check` doesn't exist in the reference repository**, and its bootstrap doesn't skip the services when
  there is no image yet. Both are **[+]** items. Until you build them, do the §3 checks by hand.
- **The database replacement has not been rehearsed** (P-41).
- **The rollback has run on staging, never after a real production failure** (R-DEP-2).
- **502 errors on 2026-12-24 and 2026-12-25 were never explained.** On 2026-12-26 sleeping free services answered
  502 for over a minute and then woke by themselves (§6.5), which may be the same thing. Sizing the JVM (P-38) is
  sensible anyway, but isn't claimed to be the fix.
- **Free-tier limits and default policies change.** Check §3 and P-37 on the day you start.

When you hit a problem this spec didn't prevent, add it to `lessons-learned.md`, and add or correct a
P-rule here in the same pull request.
