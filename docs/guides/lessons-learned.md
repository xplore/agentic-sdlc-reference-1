# Lessons learned: unanticipated problems and how to avoid them

This guide lists the problems that came up while building and deploying this reference setup that
nobody planned for. Each entry gives the symptom you will see, the root cause, what we changed, and
how to **avoid it from day one**. If you build a similar setup, read the
[top 15 checklist](#top-15-checklist) first. To have an agent rebuild everything with these
lessons already applied, give it [recreate-setup-spec.md](recreate-setup-spec.md).

The setup: GitHub Free (private repo), Claude Code agents in GitHub Actions on a Claude
subscription (no API key), Java 21 / Spring Boot / React built with Maven, Terraform with HCP state,
Render free tier, Sentry, SonarCloud, and a Windows laptop for the one-time bootstrap.

## Top 15 checklist

| # | Do this up front | Section |
|---|---|---|
| 1 | Turn on required status checks and environment reviewers, or plan detective controls for when you can't: GitHub Free private repos have neither | [GitHub Free](#1-github-free-limits) |
| 2 | Make every third-party check you rely on (SonarCloud, for example) a gate that someone looks at. A red check nobody reads is not a gate | [GitHub Free](#1-github-free-limits) |
| 3 | Create a fine-grained PAT for release-please and any automation that must trigger further workflows; `GITHUB_TOKEN` events don't start workflows | [Tokens](#2-tokens-and-secrets) |
| 4 | Store secrets with `gh secret set NAME` reading stdin, never `--body -` | [Tokens](#2-tokens-and-secrets) |
| 5 | Keep bootstrap inputs in a private KEY=VALUE file outside the repo, read as data and never sourced | [Tokens](#2-tokens-and-secrets) |
| 6 | On Windows, run bootstrap from Git Bash with `bash infra/bootstrap.sh` (there is no `make`), check every tool first, and commit `.gitattributes` | [Laptop bootstrap](#3-laptop-bootstrap-windows) |
| 7 | Never set `track_progress` on agent workflows that trigger on issue labels | [Agents](#5-claude-code-agents-in-github-actions) |
| 8 | Report every denied tool call as a workflow warning, and keep the agent transcript as an artifact | [Agents](#5-claude-code-agents-in-github-actions) |
| 9 | List bots in `allowed_bots`, make every agent end with a comment, and make agents push as the Claude App, not `github-actions[bot]`, so their runs aren't held and the CI fixer can start | [Agents](#5-claude-code-agents-in-github-actions) |
| 10 | Order the first deploy: release an image, then create the hosting services, then deploy | [Render](#6-render-free-tier) |
| 11 | On Render's free tier, replace services on config change instead of updating them in place | [Render](#6-render-free-tier) |
| 12 | Read the database name and user from the provider's connection string; never assume them | [Render](#6-render-free-tier) |
| 13 | Make smoke tests wait for the *new version*, not just for health | [Deploy](#7-release-and-deploy-pipeline) |
| 14 | Check a deployment's history of statuses, not its current one, when gating production on staging | [Deploy](#7-release-and-deploy-pipeline) |
| 15 | Expect agents to start only from events: issues opened while agents were off, or by a bot, need a manual triage re-run | [Agents](#5-claude-code-agents-in-github-actions) |

---

## 1. GitHub Free limits

**1.1 No branch protection, required checks or environment reviewers on private repos.**
- *Symptom:* `main` accepts direct pushes. A PR with a failing check can be merged, and a
  production environment can't require an approver.
- *Root cause:* these features need GitHub Pro or Team for private repositories.
- *Fix:* we added three compensating controls:
  - a `Guard main` workflow that opens an incident issue for any commit on `main` that didn't come
    from a merged PR;
  - a `PROD_APPROVERS` variable that the deploy workflow checks against the actor;
  - a "must have deployed to staging first" check.
- *Avoid:* decide up front whether you'll pay for Team or rely on detective controls. Document
  which one in an ADR (see [governance.md](governance.md)). Once the repo is public, rulesets work
  on Free, so switch to them then.

**1.2 A failing SonarCloud quality gate was merged and went unnoticed.**
- *Symptom:* a PR merged with SonarCloud reporting a C security rating ("client-side request
  forgery" and "API traversal" on `web/src/api/tasks.ts`). It was found two releases later.
- *Root cause:* SonarCloud runs as a GitHub App. Its check was red, but with no required checks
  nothing stopped the merge. The building agent's network couldn't reach sonarcloud.io, so nobody
  read the detail.
- *Fix:* we fixed the code in PR #22 and #23 (UUID-only task URLs) and added spec 003.
- *Avoid:*
  - Before Gate 2, read *every* check, including third-party ones.
  - Add "all checks green, including SonarCloud" to the reviewer agent's checklist.
  - The check-run annotations API (`/check-runs/{id}/annotations`) carries Sonar's findings, so an
    agent can read them without reaching sonarcloud.io.

**1.3 Actions may not create or approve pull requests.**
- *Symptom:* release-please fails with "GitHub Actions is not permitted to create or approve pull
  requests". Or, when allowed, its PRs never start CI.
- *Root cause:* this is a deliberate repo setting, so that an Actions approval never counts as a
  human review. Separately, events made with `GITHUB_TOKEN` never trigger further workflows.
  `workflow_dispatch` and `repository_dispatch` are the only exceptions.
- *Fix:* release-please uses a fine-grained PAT (`RELEASE_PLEASE_TOKEN`: this repo only, with
  read and write on Contents, Pull requests and Issues).
- *Avoid:* create that PAT before the first release. Any automation that needs to start other
  workflows needs a PAT or GitHub App token, or must use `workflow_dispatch`.

**1.4 Agent pushes as `github-actions[bot]` waited for approval (`action_required`).**
- *Symptom:* after the mention agent pushed a fix to a PR, every workflow run showed
  "completed / action_required", and CI never ran. This happened on PRs a person opened (#19)
  and on PRs an agent opened (#24, #27, #29).
- *Root cause:*
  - `actions/checkout` v7 persists `GITHUB_TOKEN` in a place the pinned `claude-code-action`
    doesn't clean up. Its log says "No existing authentication headers to remove".
  - That credential takes precedence over the Claude App token the action puts in the remote
    URL, so every agent `git push` authenticated as `github-actions[bot]`.
  - GitHub holds the runs such pushes trigger for a maintainer's approval. It also never starts
    `workflow_run` chains from them (§5.5b).
- *Fix (verified):* `persist-credentials: false` on `actions/checkout` in every agent workflow.
  The next agent push (to #34) came from `claude[bot]`, and its runs started at once.
- *Avoid:*
  - Set `persist-credentials: false` in agent workflows from day one. Agents should never hold
    `GITHUB_TOKEN` anyway.
  - Check the actor on the first agent push's runs.

**1.5 Agents couldn't run the build on their own PRs.**
- *Symptom:* the mention agent pushed a fix to an agent PR and reported "./mvnw is denied", even
  though `--allowedTools` allows `Bash(./mvnw *)`.
- *Root cause:* `restrict_untrusted_prs` is on by default in `claude-code-action`. The action
  can't confirm that `claude[bot]` (the author of every agent PR) has write access, so it denies
  every command that runs code from the checkout. The only sign is a warning in the job log.
- *Fix:* `restrict_untrusted_prs: false` only where the PR author is `claude[bot]` (mention
  agent) or the branch is a `claude/*` branch in this repo (CI fixer). Every other PR stays
  restricted.
- *Avoid:* after the first agent fix on an agent PR, read its reply for "could not run".

**1.6 A release image build failed with 429 from public.ecr.aws.**
- *Symptom:* "Build, sign and publish image" failed when pulling the base image.
- *Root cause:* the anonymous pull rate limit of public.ecr.aws, which is transient.
- *Fix:* re-run the failed jobs. The tag already exists, so release-please doesn't need to run again.
- *Avoid:* re-run once before debugging. If it keeps happening, mirror the base image to GHCR.

**1.7 Terraform would make a public repo private again.**
- *Symptom:* the plan for an unrelated infra change showed `visibility = "public" -> "private"`.
- *Root cause:* the repo was made public in the GitHub UI, while Terraform's `repo_is_public`
  was still `false`.
- *Avoid:* change visibility only through `repo_is_public`, and read every IaC plan line before
  approving the apply, not just the resources you meant to change.

## 2. Tokens and secrets

**2.1 Every secret held a literal "-".**
- *Symptom:* deploy failed with Render 401; release-please failed with "Bad credentials".
- *Root cause:* bootstrap stored secrets with `gh secret set NAME --body -`. The CLI stored the
  `-` itself instead of reading stdin. GitHub masks a `-` in logs, and that masking was the visible
  clue: log lines showed `***` where dashes should be.
- *Fix:* pipe the value on stdin (`printf '%s' "$v" | gh secret set NAME`). Then re-set the five
  affected secrets.
- *Avoid:*
  - Test the secret-writing path with a dummy secret, then use it in a throwaway workflow.
  - If log text that should contain dashes shows `***` instead, a secret is `-`.

**2.2 Typing six tokens on every bootstrap run was error-prone.**
- *Fix:*
  - Bootstrap reads `~/.config/agentic-sdlc/bootstrap.env` as KEY=VALUE *data*. It never sources
    it.
  - It tolerates CRLF line endings, quotes, `export` and trailing comments.
  - It ignores unknown keys and warns if the file is world-readable.
  - A token in the file is always re-saved to GitHub.
  - `infra/bootstrap.env.example` shows the format, and `.gitignore` blocks `bootstrap.env`.
- *Avoid:* design the config file in from the start. Never source it, because a sourced file
  would run as shell code.

**2.3 Sentry 404 "The requested resource does not exist" creating the project.**
- *Root cause:* an organization auth token, which can't create projects, combined with slugs that
  didn't match exactly.
- *Fix:* use a **personal** token with `project:admin`, `project:read`, `org:read` and `team:read`,
  plus the exact organization and team slugs.
- *Avoid:* say "personal token" in the accounts guide, and verify the slugs with a GET first.

**2.4 Sentry EU organizations use a different API host.**
- *Symptom:* calls to `sentry.io` fail or find nothing for EU-hosted organizations.
- *Fix:* set the Terraform provider's `base_url` to `https://de.sentry.io/api/` through a
  `sentry_region` setting.
- *Avoid:* ask for the Sentry region when the account is created.

**2.5 A Claude subscription has no API key.**
- *Fix:* `claude setup-token` creates `CLAUDE_CODE_OAUTH_TOKEN` for `anthropics/claude-code-action`.
  The Claude GitHub App is installed once with `/install-github-app`.
- *Avoid:* plan agent usage against subscription limits. Every agent run uses them.

## 3. Laptop bootstrap (Windows)

| Symptom | Root cause | Avoid |
|---|---|---|
| `make: command not found` in PowerShell and Git Bash | Windows has no `make` | Make `bash infra/bootstrap.sh` the documented entry point; `make` is only a wrapper |
| `line 77: terraform: command not found` halfway through | No tool check before work started | Check `gh`, `terraform` (1.10 or newer), `jq` and bash 4+ first, and print install hints |
| Scripts fail on `\r` | CRLF checkouts | Commit `.gitattributes` with `*.sh text eol=lf` (and `*.cmd text eol=crlf`) before any script |
| Label `422 already_exists` on the first apply | Seeding demo issues had already created labels that Terraform wanted to create | Create labels *only* with Terraform, or add `import` blocks for existing ones |
| The person didn't know where the files were | The agent worked in a cloud container | State the repo URL and the clone path, and give the exact `git clone` command |

## 4. Build and test toolchain

| Symptom | Root cause | Fix / avoid |
|---|---|---|
| UI lint ran before Node was installed | frontend-maven-plugin goals bound to later phases | Bind `install-node-and-npm` and `npm ci` to `initialize` |
| Vitest found duplicate elements | No DOM cleanup between tests | Set `globals: true` so Testing Library auto-cleans |
| An ArchUnit rule `..persistence..` matched `jakarta.persistence` | Package wildcard too broad | Scope rules to fully qualified project packages |
| SpotBugs `CT_CONSTRUCTOR_THROW` | Validation in a constructor | Validate in a static factory before constructing (also a CLAUDE.md rule) |
| An XML comment broke the e2e pom | A `--` inside an XML comment | Never put `--` in XML comments |
| Docker Hub 429, then "Data limit exceeded" from `public.ecr.aws` | Anonymous pull limits on CI runners | Use ECR Public for base images. The e2e job retries the Postgres pull, then falls back to Docker Hub's `library/postgres:16-alpine` and shows a warning annotation. Allow one re-run for other registry limits; it is an infrastructure fault, not a code fault |
| OTel agent unreadable in the image | `ADD --chmod` left the directory unreadable | Create the directory with `mkdir -m 755` first |
| A test named `*IT` would never run | There is no failsafe plugin; Surefire runs only `*Test` | Name integration tests `*IntegrationTest`, or add failsafe deliberately |
| An HTTP-level test of `?q=%20` got `[]` | MockMvc's `get(String)` treats the string as a URI template and encodes it again, so `%20` arrives as the text `%20` | Pass query values with `.param("q", " ")`, never pre-encoded in the URL string |
| SonarCloud flagged `fetch()` with user text as request forgery, even after `encodeURIComponent` and a length check | Its taint analysis accepts a regular-expression test that throws as a sanitizer, not encoding | Guard user text that reaches a URL with a validating regex (here: no control characters, 1–100 characters), then encode. If it's a true false positive, mark it "safe" in SonarCloud with a reason |
| Flaky e2e: a created task shown twice | A real race between the initial list load and a create (issue #14) | Treat flakes as bugs: find the race, fix it, and make the test deterministic with `waitFor` on a condition, not a sleep |

## 5. Claude Code agents in GitHub Actions

**5.1 The spec agent "succeeded" but did nothing ("Trigger result: false").**
- *Root cause:* `track_progress: true` on an `issues` event forces the action into *tag mode*.
  Tag mode reacts only to its own trigger label (`claude`) and ignores your prompt.
- *Fix:* remove `track_progress`. The workflow's `if:` is the trigger, and the prompt tells the
  agent to post its own start and finish comments.
- *Avoid:* never use `track_progress` on label-triggered workflows. Test each agent once on a
  throwaway issue and read its transcript.

**5.2 Agents silently couldn't do their job.**
- *Symptom:* runs were green, but no review was posted and the CI fixer pushed nothing.
- *Root cause:* the `--allowedTools` list lacked a command the agent needed, such as
  `gh pr review` or `git push`. Denied calls don't fail the run.
- *Fix:*
  - Every agent workflow has a "Report denied tool calls" step that prints
    `::warning title=Agent tool call denied::` for each entry in `permission_denials`.
  - It uploads the transcript (`execution_file`) as an artifact, kept for 14 days.
- *Avoid:* add both steps from the first agent workflow. Review the denial warnings after every
  new agent's first run.

**5.3 The review agent refused bot-initiated runs.**
- *Symptom:* "non-human actor github-actions", after another agent pushed.
- *Fix:* `allowed_bots: "claude[bot],github-actions[bot]"`. The job's `if:` still restricts which
  PRs get reviewed.

**5.4 Review action 401: "workflow file differs from the default branch".**
- *Root cause:* the Claude GitHub App token is refused when the PR's copy of the workflow differs
  from `main`'s.
- *Fix:* update the PR branch from `main` (`PUT /pulls/{n}/update-branch`).
- *Avoid:* change agent workflows in their own small PRs, and merge them before other PRs need
  them.

**5.5 The CI fixer ended silently.**
- *Symptom:* CI failed, the fixer ran, and nothing happened.
- *Root cause:* the failure was a registry rate limit. The fixer had no "not a code problem" path
  and no rule to always report.
- *Fix:* when the cause is outside the code (registry or network error, rate limit, runner
  outage), the fixer changes nothing, comments the cause and the log line, and suggests a re-run.
  Every run ends with exactly one PR comment.
- *Avoid:* give every agent an explicit "always finish with one comment" rule.

**5.5b The CI fixer never ran on an agent branch.**
- *Symptom:* CI failed three times on PR #29, and the CI fixer (`workflow_run` on CI) never
  started. It never ran on PR #12 either.
- *Root cause:* every failing run was triggered by a mention-agent push made as
  `github-actions[bot]`. GitHub doesn't start further workflows, `workflow_run` included, from
  activity caused by `GITHUB_TOKEN`. This is the same cause as the held runs in §1.4.
- *Fix (meanwhile):* whoever holds Gate 2 reads the failure and hands the exact error to the
  mention agent.
- *Avoid:* make agents push as the Claude App (§1.4: `persist-credentials: false`). Then check the
  chain once: break CI on an agent branch on purpose and confirm the fixer starts.

**5.5c Agents push without running the full build.**
- *Symptom:* the mention agent fixed what it was asked and ran the UI tests, but CI then failed on
  lint (`--deny-warnings`), and later on a backend test it had added itself.
- *Avoid:* every pushing agent runs `./mvnw verify` (or at least `npm run lint && npm test` plus
  the affected module's tests) before pushing. Make "run X before you push" part of each request.

**5.6 Agents didn't pick up issues.**
- *Root cause:*
  - Triage runs only on `issues: opened`. Six seeded issues were opened before `AGENTS_ENABLED`
    was `true`, so their triage was skipped and never retried.
  - Triage deliberately ignores bot-authored issues, such as ones the ops agent filed.
  - The spec and implement agents start only when a person adds `agent:spec` or `agent:implement`
    (Gate 1).
- *Fix:* triage has a `workflow_dispatch` input (`issue`) for catch-up runs.
- *Avoid:* turn agents on *before* seeding issues. Document that nothing moves without a gate
  label. If you want autonomy, add an orchestrator that dispatches work; don't loosen trust
  checks.

**5.7 Review findings need verifying.**
- *Examples:*
  - The reviewer flagged LF line endings in `mvnw.cmd` as blocking. They're correct with
    `*.cmd text eol=crlf`, because Git converts them on checkout.
  - The reviewer called a test weak when it was already correct.
  - Agents said "I didn't run `./mvnw verify`", which is honest but means CI is the real check.
- *Avoid:* treat agent reviews as advice. Gate 2 means a person, or a delegate, checks the claims
  against the code and the checks.

**5.8 Spec-after-code drift.**
- *Symptom:* a security fix went in without a spec, breaking "no spec, no code".
- *Fix:* spec 003 was written afterwards and says so.
- *Avoid:* even urgent fixes get a short spec PR first. It takes minutes with the spec agent.

## 6. Render free tier

**6.1 "unable to fetch image" creating the services.**
- *Root cause:* Terraform created web services from an image tag that didn't exist yet. No release
  had run.
- *Avoid:* use this order:
  1. Run the first release to publish an image.
  2. Re-run bootstrap to create the services.
  3. Deploy.

  Bootstrap must skip service creation until an image exists.

**6.2 "maintenance mode can only be configured for non-free tier services" on every update.**
- *Root cause:* the Render provider always sends `maintenance_mode` on update, and free plans
  reject it.
- *Fix:*
  - A `terraform_data.app_config` resource holds a hash of each environment's variables.
  - The service has `replace_triggered_by` on it, so a config change replaces the service instead
    of updating it.
  - The first switch needed a one-time `terraform plan -replace=...`, because creating
    `terraform_data` doesn't trigger replacement.
- *Consequence:* a replaced service gets a **new URL** (for example `taskflow-staging-bjap`).
  Terraform writes service IDs and URLs back to GitHub Actions variables, so workflows follow.
- *Avoid:* design for replace-on-change from day one. Never hard-code service URLs.

**6.3 The app crashed: `database "taskflow" does not exist`.**
- *Root cause:* Render generates the database name and user with a random suffix. The config
  assumed `taskflow`.
- *Fix:* parse host, database name and user out of
  `render_postgres.db.connection_info.internal_connection_string` with `regex()`, and build the
  JDBC URL from those.
- *Avoid:* always derive connection details from the provider's output.

**6.4 The deploy script crashed: "Cannot index array with string status".**
- *Root cause:* when a service is busy, Render queues the deploy and returns **202 with an empty
  body**.
- *Fix:* on 202, find the deploy by image digest
  (`.[].deploy | select(.image.ref == $ref or .image.sha == $sha)`). Use null-safe `jq`
  (`.id? // empty`).

**6.5 Free services sleep after about 15 idle minutes.** The first request takes up to about a
minute. Smoke tests retry readiness for up to 5 minutes. The ops agent's health probe timed out
on a cold start and filed issue #20. Probe timeouts must allow for cold starts, or the ops agent
should retry before filing an issue.

## 7. Release and deploy pipeline

**7.1 The staging smoke test failed with "expected version 0.3.2, got 0.3.1".**
- *Root cause:* Render reports "live" when the new instance passes its health check. The old
  instance keeps answering for a few seconds while traffic switches over. The version check ran
  0.3 seconds after "live".
- *Fix:* retry the version check for up to 3 minutes. Any other version after that still fails.

**7.2 Production gate: "v0.2.0 has no successful staging deployment".**
- *Root cause:* each new deployment marks earlier ones `inactive`, so the *current* status of the
  staging deployment wasn't `success`.
- *Fix:* check the status history: `any(.[]; .state == "success")` over
  `/deployments/{id}/statuses`.

**7.3 Deploy the right environment.** `workflow_dispatch` defaults to `staging`. Always pass
`-f environment=production` explicitly, and confirm the run's `TARGET_ENV` line in the log.

**7.4 Test-only changes don't cut a release.** release-please releases only for `feat` and `fix`
commits (and breaking changes). A `test:` or `docs:` merge shipping nothing is expected.

**7.5 Pin actions by SHA, resolving annotated tags to the commit.** An annotated tag's SHA is
not the commit's. Use `git ls-remote <repo> 'refs/tags/vX^{}'` (the peeled ref) for trivy,
sbom-action, claude-code-action and others.

## 8. Terraform and IaC

| Symptom | Root cause | Fix / avoid |
|---|---|---|
| Modules tried to use `hashicorp/github` and `hashicorp/render` | Child modules without `required_providers` default to the `hashicorp/` namespace | Add a `versions.tf` with `required_providers` to every module |
| `TF_VAR_prod_approvers` broke with more than one approver | A shell expression built invalid HCL lists | Build list variables with `jq -c` into JSON |
| A deprecation warning on every plan (`dsn_public`) | Provider deprecations | Use `dsn["public"]`; read the provider changelog on each upgrade |
| Removed `vulnerability_alerts` argument | Provider API change | Use the newer resource or argument the provider names |
| A claim that iac.yml "only plans on push" | It actually applies on push to `main` for `infra/**` when the actor is in `PROD_APPROVERS` | Document exactly when IaC applies, and run plans with `apply=false` to check for drift |

## 9. Observability and security tooling

- **Keep tokens away from LLM agents.** The ops agent originally needed the Sentry token. Now a
  deterministic collect step gathers the data, and the agent only reads the result.
- **Trivy `GIT-0003` false positive:** an inline `#trivy:ignore:GIT-0003` with a justification.
  Never disable the scanner.
- **Gitleaks 403 on Dependabot PRs:** the job needs `pull-requests: read`.
- **shellcheck SC2155 and SC2337:** use here-strings and separate declarations. Run shellcheck in
  CI from the start.

## 10. Working with a cloud-hosted building agent

If the building agent runs in a sandboxed cloud session, as this one did:
- **Its network was restricted.** These hosts were blocked: api.render.com, sonarcloud.io,
  registry.terraform.io, the onrender.com app URLs and GitHub GraphQL.
  - Use GitHub REST, not GraphQL. `gh workflow run` uses GraphQL, so dispatch with
    `gh api -X POST .../actions/workflows/X.yml/dispatches` instead.
  - Validate Terraform against a local provider mirror built from GitHub releases.
  - Read app logs and Render state through GitHub Actions output.
- **Some GitHub API paths were refused** (Actions variables, branch deletion). Plan for the person
  to do those, or route them through a workflow.
- **The person runs local steps:** bootstrap needs their laptop, with their tokens and
  `terraform`. Write every local step as a copy-paste command for the person's shell, and say
  which shell.

## 11. Diagrams and Word copies

- Mermaid issues:
  - Subgraph `direction` is ignored when nodes link across subgraphs, so link the subgraphs
    themselves.
  - Emoji render as boxes.
  - Tall pipelines read better left to right (`LR`).
- pandoc DOCX issues:
  - Tables come out half width (set `tblW` to 5000 pct).
  - Empty header rows appear.
  - Wide images need landscape sections. Tag them explicitly (`%% layout: landscape`) so that
    neighbouring sections don't double up.
- Rebuilding every `.docx` rewrites all of them. Commit only those whose content changed.
