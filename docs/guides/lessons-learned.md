# Lessons learned: unanticipated problems and how to avoid them

This guide lists the problems that came up while building and deploying this reference setup that
nobody planned for. Each entry gives the symptom you will see, the root cause, what we changed, and
how to **avoid it from day one**. If you build a similar setup, read the
[top 20 checklist](#top-20-checklist) first. To have an agent rebuild everything with these
lessons already applied, give it [recreate-setup-spec.md](recreate-setup-spec.md).

The setup: GitHub Free (private at first, now public), Claude Code agents in GitHub Actions on a Claude
subscription (no API key), Java 21 / Spring Boot / React built with Maven, Terraform with HCP state,
Render free tier, Sentry, SonarCloud, and a Windows laptop for the one-time bootstrap.

## Top 20 checklist

| # | Do this up front | Section |
|---|---|---|
| 1 | Start with a public repo and a ruleset, or plan detective controls: GitHub Free private repos have no required checks and no environment reviewers | [GitHub Free](#1-github-free-limits) |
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
| 15 | Expect agents to start only from events: issues opened while agents were off need a manual triage re-run, and a bot's issues are ignored unless you allow that bot | [Agents](#5-claude-code-agents-in-github-actions) |
| 16 | Run every new workflow once on its real event. Tested scripts inside a workflow that never starts prove nothing | [Agents](#5-claude-code-agents-in-github-actions) |
| 17 | Don't use `pull_request_target`: GitHub blocks it by default in public repos | [GitHub Free](#1-github-free-limits) |
| 18 | Size the JVM for 512 MB with explicit caps, and test the real image at that limit | [Render](#6-render-free-tier) |
| 19 | Expect a cold start of up to 3 minutes (about 1 with a class-data archive in the image), and probe in an order that can't mistake it for an outage | [Render](#6-render-free-tier) |
| 20 | Put the free database's 30-day expiry in a calendar, and practise the rebuild | [Render](#6-render-free-tier) |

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

**1.6 Image pulls from public.ecr.aws failed again and again ("429", "Data limit exceeded").**
- *Symptom:* the e2e job, a release PR and two release image builds failed while pulling Postgres or
  the Java base image. It had nothing to do with the change being tested.
- *Root cause:* anonymous pulls are limited per IP address, and GitHub's runners share addresses.
- *What didn't last:* re-running. It worked, but the problem came back in the next job that pulled an
  image. We added the fallback one job at a time (#97, #99, #136, #138).
- *Fix:* every pull falls back to the same official image on Docker Hub and prints a warning. In the
  release, a second build step uses Docker Hub as `BASE_IMAGE`, and a check refuses an empty digest
  before signing. If the tag already exists, release-please doesn't need to run again.
- *Avoid:* put the fallback in every job that pulls an image from day one. An image that exists on one registry only,
  such as actionlint, gets a retry instead: a broken download of it failed a check on the release PR of v0.28.0, while the
  same check passed on the same commit in a second run.

**1.7 Terraform would make a public repo private again.**
- *Symptom:* the plan for an unrelated infra change showed `visibility = "public" -> "private"`.
- *Root cause:* the repo was made public in the GitHub UI, while Terraform's `repo_is_public`
  was still `false`.
- *Avoid:* change visibility only through `repo_is_public`, and read every IaC plan line before
  approving the apply, not just the resources you meant to change.

**1.8 A workflow on `pull_request_target` never started (`startup_failure`).**
- *Symptom:* merging a spec should have started the implement agent. Every run of the workflow showed
  `startup_failure` with no jobs and no log. It was noticed only when the agent didn't start.
- *Root cause (very likely):* since 2026-12-02 GitHub
  [blocks this event by default in public repositories](https://github.blog/changelog/2026-11-02-pull_request_target-blocked-by-default-december-2).
  The timing and symptoms match. We couldn't read GitHub's own message from the building session.
- *Fix (#140):* run on `push` to `main` with `paths: ["specs/**"]`, and find the pull request from the
  commit. That needs fewer rights and always runs main's own code. A test now fails if any workflow
  uses the blocked event. Proven on the next merge (#141): the label was added and the agent started
  within seconds.
- *Avoid:* don't re-enable the event. Design post-merge automation on `push`.

**1.9 A single maintainer can't satisfy "one approval" on their own pull requests.**
- *Root cause:* GitHub never counts an author's own approval, and the release PR is opened with the
  maintainer's token, so it counts as theirs.
- *Fix:* repository admins may bypass the ruleset **only by merging a pull request**, never by pushing.
  Agents aren't admins, so their PRs still need the code owner.
- *Avoid:* decide this when you write the ruleset. Remove the bypass once there is a second maintainer.
- *Also:* required checks must run on every PR. Never require a workflow that has a `paths:` filter. And
  because branches must be up to date with `main`, open PRs re-run their checks after each merge, so
  merge small batches in order.

**1.10 "Does not close #78" closed issue #78.**
- *Root cause:* GitHub looks for "close #78" in a merged PR's description and ignores the "not" (#153).
- *Avoid:* write "Part of #78", and check that the issue is still open after a partial merge.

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
| Docker Hub 429, then "Data limit exceeded" from `public.ecr.aws` | Anonymous pull limits on CI runners | Use ECR Public first and fall back to Docker Hub, in every job that pulls an image (§1.6). It is an infrastructure fault, not a code fault |
| OTel agent unreadable in the image | `ADD --chmod` left the directory unreadable | Create the directory with `mkdir -m 755` first |
| A test named `*IT` would never run | There is no failsafe plugin; Surefire runs only `*Test` | Name integration tests `*IntegrationTest`, or add failsafe deliberately |
| An HTTP-level test of `?q=%20` got `[]` | MockMvc's `get(String)` treats the string as a URI template and encodes it again, so `%20` arrives as the text `%20` | Pass query values with `.param("q", " ")`, never pre-encoded in the URL string |
| SonarCloud flagged `fetch()` with user text as request forgery, even after `encodeURIComponent` and a length check | Its taint analysis accepts a regular-expression test that throws as a sanitizer, not encoding | Guard user text that reaches a URL with a validating regex (here: no control characters, 1–100 characters), then encode. If it's a true false positive, mark it "safe" in SonarCloud with a reason |
| The UI and the API disagreed on the maximum search length (#30) | `@Size` and JavaScript's `length` count UTF-16 units, so an emoji counts as two | Count code points in every layer, with a boundary test that uses emoji |
| A concurrent rename could surface as a 500 | The unique-index violation is raised at commit, outside the service method's `try` | Flush inside the method, translate the exception to 409, and test with two threads |
| A rate limit could be avoided with `;x=1` in the path | The filter compared the raw path, while the framework ignores path parameters | Match the route the way the framework does, and test the trick. The AI review had called that PR fine |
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
  - The implementer job also fails when the agent opened no PR and left no comment beyond
    "started" (#78: a refused `git checkout -q -b` made it stop silently). Its instructions now
    give the exact git commands, one per call, and require a closing comment with the PR link or
    the blocker (#151).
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
  - Triage ignored every issue by a bot, including the ones our own ops agent opened (#171, #177).
  - The spec and implement agents start only when a person adds `agent:spec` or `agent:implement`
    (Gate 1).
- *Fix:* triage has a `workflow_dispatch` input (`issue`) for catch-up runs, and accepts issues by `claude[bot]`.
  Other bots and people without write access are still ignored.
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

**5.9 The implementer stopped because the work needed Docker.**
- *Symptom:* on #126 the agent wrote no code. Its spec asked for startup times measured in a container,
  and `docker` isn't on its allow-list. It said so and refused to invent numbers, which was right.
- *Root cause:* the spec didn't ask who could run its own test plan.
- *Fix (#141):* the agent writes the scripts and the change. A CI job without secrets builds the images
  before and after, measures them and prints the numbers.
- *Avoid:* don't give an agent Docker. It means control of a runner that also holds the agent's
  credentials. For each test in a spec, write down where it runs.

**5.10 Specs that mix agent work and maintainer work.**
- *Symptom:* agents can't edit `.github/`, `infra/` or `.claude/`, so criteria that needed those paths
  waited for a maintainer. One had to land *before* the agent's PR: the OTel agent needed a larger
  memory cap in Terraform (#133) before the image changed (#132).
- *Avoid:* every spec has two lists, "agent may write" and "maintainer implements", and says what goes first.

**5.11 The scripts were tested, but the workflow around them was broken.** This happened four times:
  - a composite action read `vars`, which isn't available there, so the mode was always empty. actionlint
    didn't catch it (#89);
  - the fact-gathering scripts needed `GATEKEEPER_LOGIN`, and no workflow set it (#114);
  - the spec hand-off never started at all (§1.8);
  - the cold-start job was green with nothing measured, because the agent's scripts were not executable and
    the job skipped them (#143). Agents can't set the executable bit, so a maintainer does.
- *Root cause:* unit tests with a fake `gh` cover the script, not its trigger, inputs or permissions.
- *Avoid:* add a static test for the wiring, and link one real run on the real event before calling a
  workflow done. If that isn't possible yet, write "not proven yet" in the PR. A check that cannot do its work
  must fail, not skip.

**5.12 An app that hands work to an agent is refused as a bot.**
- *Fix (#134):* list the app in `allowed_bots`, only on the agents it hands work to. The mention agent
  accepts it only for comments that start with a fixed marker.

**5.13 Two writers on one branch.**
- *Symptom:* the CI fixer pushed its own fix to a `claude/*` branch while a maintainer session was
  fixing the same failure (#136). The merge conflict had to be resolved by comparing the two.
- *Avoid:* fetch before pushing, and keep one fix. The mention agent may also push a new branch without
  opening a PR, so look for a "Create PR" link in its reply.

**5.14 A safety limit that could never trigger.**
- *Symptom:* the daily cap on autonomous merges read `autonomous_merges_today: 0`, a fixed value. It was
  found in review before any gate used it.
- *Avoid:* test each limit by reaching it. A count that can't be read must stop the action, not become 0.

**5.15 Approved specs still said "Draft".**
- *Symptom:* nothing updated the status when a spec merged, and an implementer asked whether its spec
  was approved.
- *Fix:* the template says that a spec on `main` is approved.

**5.16 One agent was fixed, but the others had the same gap.**
- *Symptom:* after the implementer's silent stop was fixed (#151), the review agent did the same thing twice on
  a large PR (#154), with a green job. An audit found that six more agents could stop unnoticed.
- *Root cause:* the full diff was saved to a file the reviewer may not open, and it gave up. No job checked
  that its agent had finished. The ops agent writes nothing when all is well, so a run that gave up looked healthy.
- *Fix (#155):* one shared check in every agent job, a stated outcome from the ops agent, a test that fails
  when a new agent workflow lacks the check, and instructions to read large PRs one file at a time.
- *Avoid:* when one agent has a fault, check all of them the same day.

**5.17 Tests with a fake GitHub passed, and the scripts failed on the real one** (#161).
- *Symptom:* three faults in the deploy rules, each of which would have sent every release to a person:
  - 100 deployment records counted as "unreadable", and staging already had 75;
  - the head of `main` had 116 check runs, nearly all from skipped jobs, so the real results were on page two;
  - a full page of check runs is larger than one command-line argument may be.
- *Also* (#165): `jq -e` reports a plain `false` or `null` as a failure. The breaker's hourly job would have failed
  every time there was nothing to do. Use `-e` only when `false` and `null` really are errors.
- *Root cause:* the fake data was small and tidy. The scripts failed safe, so nothing looked broken.
- *Avoid:* run each read-only script once against the real repository before merging it, and give the fake data
  real sizes. "Always hands over to a person" is also a fault: test that the good case gets through.

**5.18 A test failed at random on a busy machine.**
- *Symptom:* a wiring test failed once, then passed three times. With 60 copies running at once, 8 failed.
- *Root cause:* `command | grep -q text` under `set -o pipefail`. `grep -q` stops at its first match, the command
  before it is killed while still writing, and the pipe reports a failure although the text was found. One real script
  had it too, where "yes, the spec is approved" could turn into "no".
- *Avoid:* write `grep -q text <<<"$(command)"`. `test-no-early-exit-pipes.sh` refuses the other form.

**5.19 A security check was red on `main` from the second commit, and nobody noticed** (#162).
- *Symptom:* SonarCloud's rating of `main` failed for days while every pull request passed.
- *Root cause:* it rates a pull request on its new lines only, and the whole project on `main`. It wasn't a required
  check, and nothing looked at the results on `main`.
- *Avoid:* look at every check on `main` after the first few merges. The daily ops check now collects the failed ones
  (`tools/ops/failed-checks.sh`) and opens an issue for each new one.
- *Reading it took longer than fixing it:* the project was imported while the repository was private, and it stayed
  private on SonarCloud after the repository became public. Its API then says "Project doesn't exist" to anyone not
  signed in. Make it public there too (*Administration, Permissions*), and allow `sonarcloud.io` in the agent's network.
- *The five findings:* a database password in `docker-compose.yml` (twice), `npm ci` without `--ignore-scripts`
  (twice), and a workflow-wide read permission. The local password is now random (`deploy/local-env.sh`).

**5.20 Scheduled workflows start hours late, or not at all.**
- *Measured:* the daily ops check is set for 06:17 UTC and started between 13:04 and 14:01 on five days in a row. The
  circuit breaker's hourly schedule started once on its first day, at 13:41 UTC, and not again in the next 2.5 hours.
- *Root cause:* GitHub runs schedules when it has capacity, and may drop them. We don't know why ours are this late.
- *Avoid:* start anything that matters from an event (the breaker also runs after each CI run on `main`), and use a
  schedule only as a backup. Check that a new schedule has really fired before you rely on it.

**5.21 The documents fell behind the project.**
- *Symptom:* a full check on 2026-12-26 found the IaC guide giving the wrong default for `repo_is_public`, the governance
  guide describing an approval step that was switched off, SonarCloud missing from the account list, and no mention that a
  copy must replace the owner's username and app ID.
- *Root cause:* the docs agent looks at one merged pull request at a time. Nobody compared all documents with the code.
- *Avoid:* compare them regularly, starting from the last commit checked. Test instructions as a newcomer would read
  them: what is only true for the first owner?

**5.22 The kill switch didn't cover everything.** `AGENTS_ENABLED=false` stops the agents and the spec and merge gates,
but the deploy gate never reads it. Nothing happened, because every gate is `human`. List what each switch stops, and
check it against every workflow that can act.

**5.23 Specs described the action, but not what the screen shows afterwards.**
- *Symptom:* in spec 025 (sort by due date), changing a due date left the task in its old place. Spec 026 (edit a task)
  didn't say which version of the task the form sends, so a save could overwrite someone else's change.
  The first reached the pull request; the second was stopped at Gate 1. The review agent had approved both.
- *Root cause:* the agents checked the criteria that were written, and nobody asked which ones were missing. Three tests
  also couldn't fail: one checked the order of a list with one match.
- *Fix:* the spec-writer and reviewer instructions now ask what is shown after every action, after a reload and after an
  error, and whether each test would fail without the feature.
- *That wasn't enough:* the first review with the new instructions (#189) said it had only skimmed the screen's code. It
  missed that opening a second edit form threw away the text typed in the first. The reviewer must now post a table with
  every action, what is shown afterwards and which test says so.
- *The table helped, but not fully:* the first one (#197) listed the case where a task is saved but the list can't be
  refreshed, and accepted it because an error was shown. The user would have seen a general error and an empty form, and
  added the task again. The reviewer must now also say what the user would believe after an error.
- *With that rule* the reviewer blocked the next spec (#200) by itself: pressing Cancel while the delete was running
  would have looked like stopping it. A maintainer still found cases it missed in that spec and the one after it.
- *Avoid:* at Gate 1, list every action that changes what is on the screen, and look for each one in the spec. Ask an
  agent for evidence you can check, such as a table, rather than telling it to be careful.

**5.24 An agent finished before its work was pushed, and the run was green.**
- *Symptom:* on #189 the agent made five fixes in under two minutes. Its last message said that `./mvnw verify` was
  still running. Nothing was committed, so the work was lost with the runner. It took 40 minutes to notice.
- *Root cause:* it had most likely started the build as a background command. A run in GitHub Actions ends with the
  agent's last message, so nobody was there to commit when the build finished. This workflow also had no check on the
  result, because the action's own progress comment was taken as proof.
- *Fix:* `CLAUDE_CODE_DISABLE_BACKGROUND_TASKS=1` in every agent workflow, with a 15-minute limit per command. Every
  agent that can push now fails if it leaves changes or commits behind.
- *Avoid:* judge an agent by what it pushed, not by its comment. When you wait for an agent, watch its run too, not only
  the branch.

**5.25 The review agent can't review a change to its own workflow.**
- *Symptom:* #190 changed `agent-review.yml`. The review job was green, but there was no verdict.
- *Root cause:* the action refuses to run when its workflow file differs from the one on `main`, so that a pull request
  can't change its own reviewer. This is right, and nothing is broken.
- *Avoid:* keep changes to `agent-review.yml` small. A person checks them, tries them outside the pull request, and
  writes down what was tried.

**5.26 Repeated test code failed the quality gate twice in a row.**
- *Symptom:* SonarCloud failed #189 (3.9% duplicated new code) and #198 (13%); the limit is 3%. Each cost another round
  with the agent.
- *Root cause:* the agent wrote one test per criterion, as the spec's test plan lists them, and copied the set-up. It
  can't see SonarCloud's result while it works, and nothing told it that tests count too.
- *Avoid:* say it in the implementer's instructions: cases that differ only in data are one table of cases, and shared
  set-up is a helper. Fix the tests; don't exclude them from the check. The next feature (#202) passed the
  check on its first push.

**5.27 A screen that passed every test was cut off at the edge of the window.**
- *Symptom:* the question before deleting a task (#202) had 190 passing web tests, a green Playwright journey and an
  approving review. In a window 1000 px wide it was a column of one or two words per line, partly outside the window.
  Looking at it also showed an older problem: on a phone the whole page is wider than the screen (#203).
- *Root cause:* Vitest runs in jsdom, which doesn't lay out the page. The Playwright journey clicks a button wherever it
  is. The reviewer reads code. The new element had a class name without any style, and nobody looked at the page.
- *Avoid:* before merging a change to a screen, a person opens it in a real browser at 390 px and 1000 px, with every new
  state open. The spec says where a new element goes, and a Playwright test compares
  `document.documentElement.scrollWidth` with the window. Those tests came with #203 (`ResponsiveLayoutE2eIT`): run
  against the version before the fix, 12 of the 16 fail. The other four cover *Manage tags*, which already fitted.
  Such a test only sees what it measures. The form for a task's tags (#215) had the right width, but a large empty gap,
  because a flexible width of 8rem became a height in a column, and its errors were grey instead of red. Only looking at
  the screenshots showed that.

**5.28 A spec asked the agent for a check it can't do.**
- *Symptom:* spec 029 said "the implementer confirms that each browser test fails before the change". Agents have no
  Docker and can't run the browser tests, so the agent could only have skipped it or claimed it without doing it.
- *Avoid:* the spec-writer's instructions say what agents can't run. At Gate 1, ask of every check: who can do this?

**5.29 Browser tests written by an agent that can't run them had mistakes.**
- *Symptom:* the first CI run failed for #203 and again for #195. One test looked for a task by its title while the title
  was in an input. One expected `main` to be 720 px wide, without its padding. One looked for the label "Status", but a
  `<label>` around a `<select>` also contains the text of the options.
- *Root cause:* CI is the first place where these tests run, so the first run is really the first try.
- *Avoid:* expect one round of fixes. The CI fixer solved all three without help. Before merging, read what it changed (is
  the test corrected, or weakened?) and run a new browser test against the version before the change: it has to fail there.

**5.30 The implementer left out tests that the approved spec asked for.**
- *Symptom:* the pull request for the status filter (#210) listed "gaps against the spec's test plan": 2 of the 14
  criteria had no test at all, and 7 had only part of the planned tests. Another test was named after a failed search
  but never searched. The review called all of this non-blocking.
- *Root cause:* the instructions said "write tests named after each AC", not that the whole plan is part of the work.
  The reviewer had no rule for a missing test.
- *Avoid:* the implementer writes every test in the plan, and the reviewer blocks when one is missing. For a test that
  protects one line, ask the agent to remove that line and show that the test fails. The next feature (#215), written
  with these instructions, had every planned test in its first version and explained where it deviated from the plan.

**5.31 All web tests passed, and the build failed on a type error.**
- *Symptom:* on #210 the agent ran 242 web tests and the linter, both clean. CI failed in `npm run build`.
- *Root cause:* Vitest removes the types without checking them. Only `tsc`, which is part of the build, checks them.
- *Avoid:* the UI commands in `CLAUDE.md` include the build. They also have the exact form that the agents' permissions
  allow, `npm --prefix web …`. The old text said `cd web && npm test`, which the allow list refuses, and the CI fixer
  reported on the same pull request that it couldn't run the tests.

**5.32 A saved or typed value could disappear without a word.**
- *Symptom:* found in the Gate 1 reviews of specs 030 and 031, before any code. With the list filtered by "Done", a new
  task would not appear and look lost. A tag that is typed but not added with Enter would be dropped by "Save". The form for
  a new task already did this with tags (#212, fixed by spec 032).
- *Root cause:* the specs described what is sent, not what the user believes when something isn't.
- *Avoid:* the spec-writer now asks both questions. A result that isn't visible gets a message.

**5.33 The browser tests failed twice before any test ran.**
- *Symptom:* on #215, Maven Central answered 429, and 403 after a re-run, for `exec-maven-plugin`, which installs Chromium.
- *Root cause:* the build job and the browser test job had the same cache key. The build job finished first and saved a
  cache without that plugin. The browser test job then found an exact match, and in that case nothing new is saved. So
  every run downloaded the plugin, which nobody noticed until Maven Central refused.
- *Avoid:* a job that needs other dependencies gets its own cache key (`cache-dependency-path` in `ci.yml`, #216). Later
  runs restored that cache. A release changes the version in every `pom.xml`, and with it the key, so the first runs after
  a release still download everything.

**5.34 A bug fix was released as a feature.**
- *Symptom:* the fix for #212 became v0.28.0 instead of v0.27.1.
- *Root cause:* the implementer titled its PR `feat(ui)`, because the fix adds a message. The title becomes the commit, and
  release-please takes the version from its type. The reviews looked at the code and not at the title.
- *Avoid:* the implementer's instructions now say when to use `fix`. Read the PR title at Gate 2. The title can still be
  edited until the merge.

**5.35 Nobody reviews a Dependabot PR unless a person does.**
- *Symptom:* the first weekly round after the project went live (#222, #223, #224) was green, with `review` shown as
  skipped. #223 replaced the Maven wrapper scripts: `mvnw.cmd` grew from 189 to 1,227 lines.
- *Root cause:* the review and docs agents skip PRs by `dependabot[bot]`, on purpose. Green checks prove little about a
  file that CI never runs, and CI runs on Linux, so it never runs `mvnw.cmd`.
- *Avoid:* before the merge, compare what the PR brings with its official source. Here both wrapper scripts were identical
  to the files on Maven Central, the action's commit was the one behind its release tag
  (`git ls-remote <repo> 'refs/tags/<tag>*'`), and every npm address pointed to `registry.npmjs.org`. Read the release
  notes for "breaking" and "security". Merge one PR at a time: each needs an update from `main` and new checks.
- *Missed before the merge:* Dependabot commits files without applying `.gitattributes`, so #223 stored `mvnw.cmd` with
  Windows line endings. Every fresh clone then showed the file as modified, with no edit made, and all checks were green.
  After a wrapper update, run `git ls-files --eol mvnw.cmd`: it must say `i/lf`. If it says `i/crlf`, run
  `git add --renormalize mvnw.cmd` and commit.

## 6. Render free tier

**6.1 "unable to fetch image" creating the services.**
- *Root cause:* Terraform created web services from an image tag that didn't exist yet. No release
  had run.
- *Avoid:* use this order:
  1. Run the first release to publish an image.
  2. Re-run bootstrap to create the services.
  3. Deploy.

  Better: let bootstrap skip service creation until an image exists. Ours still doesn't, so its first run stops there.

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

**6.5 Free services sleep after 15 idle minutes, and waking took about 3 minutes.**
- *Measured:* 162 s on staging and 180 s on production for the first request (#119). Everything after it
  took under 1 s. An earlier version of this guide said "about a minute", which is what Render quotes. A
  Java app on a fraction of a CPU is slower.
- *Consequences:* smoke tests retry readiness for up to 5 minutes. Probes need the order in §9.1. A
  visitor to the demo waits, so wake it up before you show it.
- *Fix (#143):* an AppCDS archive built into the image, and `-XX:TieredStopAtLevel=1`. At 0.1 CPU start-up fell
  from 176 s to 47 s. On Render both environments woke within 61 s. The price is roughly 29% less peak
  throughput, so remove the flag on a paid plan with steady load. Details: [cold-start.md](cold-start.md).
- *Avoid:* measure at 0.1 CPU before the first deploy. That CI run came within the range Render showed, so the
  problem could have been seen on day one.

- *Also* (#171): on 2026-12-26 both sleeping services answered an instant 502 for at least 80 seconds, then woke in
  under a minute with nothing changed. The daily check probed once and reported an outage. It now tries again for
  6 minutes and records how long the errors lasted. A visitor in that time sees Render's error page. Why Render
  answered 502 instead of holding the request is not known; the 502s of 2026-12-24 and 2026-12-25 may be the same.

**6.6 The JVM's default sizing didn't fit 512 MB.**
- *Root cause:* `MaxRAMPercentage=75` allows a 384 MB heap. Class metadata, compiled code, thread stacks
  and buffers come on top of that, so the total could pass the limit.
- *Fix (#132, #136):* explicit caps that add up to 446 MB with 60 threads, and a CI job that loads the
  real image at `--memory=512m`. It peaks at about 350 MB. See [jvm-memory.md](jvm-memory.md).
- *Watch out:* the OpenTelemetry agent needs a larger metaspace cap (192 MB) and about 85 MB more.
  `JAVA_TOOL_OPTIONS` on the host *replaces* the image's flags; use `JDK_JAVA_OPTIONS` to add to them.
- *Not claimed:* that this explains the 502 errors of 2026-12-24 and 2026-12-25. Their cause is unknown.

**6.7 One free database, and it expires.**
- Staging and production share one Postgres instance, with a schema each.
- Render [locks a free database 30 days after creation](https://render.com/docs/free) and deletes it 14
  days later. A workspace may have only one. While the locked one still exists, a plain
  `terraform apply` sees nothing to create, so it has to be replaced.
- Put the date in a calendar, and follow [rebuild-infra.md](../runbooks/rebuild-infra.md). The data is
  lost. We haven't had to do this yet, so practise it before it is urgent.

**6.8 A replaced service starts on the `latest` image.**
- *Root cause:* a config change replaces the service (§6.2). Terraform knows the image name, not which
  release was running, so the new service starts on `latest`, which may be newer than what production had.
- *Avoid:* redeploy the current version after every apply that replaces a service.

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

**7.3 Deploy the right environment.** The manual deploy form currently defaults to `production`. Always
choose the environment explicitly, and check the run's name, which shows the version and the target.

**7.4 Some changes don't cut a release, and some do by surprise.** release-please opens a release PR for every commit
type that is visible in `release-please-config.json`: here `feat`, `fix`, `perf`, `deps` and also `docs`. A `test:`, `ci:`
or `chore:` merge ships nothing. An earlier version of this guide said the same of `docs:`, which was wrong. Leave a
release PR that holds only documentation open until there is code to ship, or each text change means a production deploy.

**7.5 Pin actions by SHA, resolving annotated tags to the commit.** An annotated tag's SHA is
not the commit's. Use `git ls-remote <repo> 'refs/tags/vX^{}'` (the peeled ref) for trivy,
sbom-action, claude-code-action and others.

**7.6 An approval was wasted on a request that could never work.**
- *Symptom:* a production deploy was approved, then failed because the version was `0.13.0`, not `v0.13.0`.
- *Root cause:* the inputs were checked inside the job that waits for the approval.
- *Fix (#93):* a read-only preflight job checks the request first. The deploy job repeats the checks.

**7.7 Deploys were green while nobody checked full health.**
- *Root cause:* Render and the smoke test both used the readiness probe only, so a slow or failing
  `/actuator/health` could go unnoticed.
- *Fix (#49, #50):* time limits on database connections and reads, and the smoke test requires the full
  endpoint to say UP within 10 s.

**7.8 One maintainer approving their own deploys.** The approval click held up releases without adding a
second opinion, so the owner turned it off. The other checks stay. See
[ADR 0009](../adr/0009-unattended-production-deploys.md).

**7.9 Wiring an automatic rollback has traps that only show when it is needed** (#154).
- A job timeout *cancels* the smoke test instead of failing it, so nothing rolls back. Make the job's timeout
  longer than the deploy wait plus the smoke test.
- GitHub refuses to start a workflow whose caller doesn't grant every permission the called jobs ask for, even
  when those jobs would be skipped. The release workflow would have stopped deploying to staging.
- *Proof:* a drill on staging treated v0.19.0 as failed, and v0.18.0 was live and tested about 4 minutes
  later. It also showed what the tests missed: the incident text said "Production" on staging.
- *Avoid:* make the drill part of building the rollback, and repeat it after every change to it.

**7.10 A deploy hung at Render for 15 minutes, then worked on the second try** (#177).
- *Symptom:* Render stayed at `update_in_progress` until our 15-minute limit. Earlier deploys took 64 to 80 seconds, and
  the same image had just gone live on staging. Production kept serving the old version, so nobody was affected.
- *Root cause:* not known. The app had not changed, which points to Render, but nobody read its logs.
- *Avoid:* keep the time limit, check which version is live and healthy (*Actions, Agent - ops*), and retry **once**. If
  it hangs again, read the deploy log in the Render dashboard first. No rollback runs in this case, and none is needed.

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

**9.1 Our own probe order caused two false incidents (#20, #119).**
- *Symptom:* `/actuator/health` "hung" for 90 s on both environments while `/actuator/info` answered.
- *Root cause:* the check called health first. The call used up its 90 s while the instance woke up, and
  then info answered. It looked like a broken health check, and we first diagnosed it as one.
- *Fix (#123):* call info first with a 240 s limit, then health, then each component, and record the times.
- *Avoid:* on a host that sleeps, the first probe measures the wake-up. In an incident, keep what was
  measured apart from what is guessed, and correct the issue when the guess turns out wrong.

**9.2 Shell traps in the checks themselves.**

| Symptom | Root cause | Avoid |
|---|---|---|
| A check failed at random, though the text it looked for was there | `docker logs … \| grep -q` under `pipefail`: grep exits at the first match and the left side is killed | Read the output into a variable, then `grep -q … <<<"$var"` |
| 677 requests got no answer in a load test | The load script, not the app: one connection per request used up about 28,000 local ports | Reuse connections |
| The thread check failed at 46 against a budget of 40 | The budget came from a lighter load | Set budgets from the CI run itself, with headroom, and keep the memory sum in step |
| SonarCloud flagged `http://` in a test script | A clear-text URL built from a variable host | Write `127.0.0.1` in the URL and read only the port |

## 10. Working with a cloud-hosted building agent

If the building agent runs in a sandboxed cloud session, as this one did:
- **Its network was restricted.** These hosts were blocked: api.render.com, sonarcloud.io (allowed later),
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
