# Governance and security

What stops an AI agent, or a person, from shipping something harmful, and who is accountable.

## Principles

1. **Humans decide, agents propose.** Three human gates: spec, merge, production.
2. **Deterministic gates beat judgment.** Anything a tool can check, a tool checks, on every
   change, and nobody (human or agent) may weaken it to get green.
3. **Least privilege, defence in depth.** Each layer assumes the one before it failed.
4. **Everything is recorded.** GitHub is the audit trail: issues, specs, PRs, reviews,
   workflow logs, deployment records.

## The three human gates

| Gate | Decision | Who | Enforced by |
|---|---|---|---|
| 1. Spec | *Should we build this, this way?* | A maintainer merges the spec PR | Implementer refuses without a merged spec |
| 2. Merge | *Is this change correct and safe?* | A CODEOWNER merges | CODEOWNERS + required checks (public) / guard-main (private) |
| 3. Production | *Ship this release now?* | Someone in `PROD_APPROVERS` | `deploy.yml` approver check + staging-first check (+ environment reviewers when public and `require_environment_approval` is true; this repo sets it to false in `iac.yml`, so the person who starts the deploy is the approval) |

## Guardrail layers

| Layer | Control | Where |
|---|---|---|
| Instructions | Role prompts, project rules | `.claude/agents/`, `CLAUDE.md` |
| Tool allow-list | Exact commands per workflow | `--allowedTools` in `agent-*.yml` |
| Deny rules | Reading secrets, merging, applying, force-pushing | `.claude/settings.json` |
| Hooks | Hard blocks with tests in CI | `.claude/hooks/` |
| Token scopes | Minimal `permissions:` per job; no deploy or cloud secrets for agents | workflows |
| Platform | CODEOWNERS, rulesets, environments, required checks | `.github/CODEOWNERS`, `infra/modules/github` |
| People | The three gates | above |
| Production deploy gate | After a release passes staging, fixed rules decide whether the gatekeeper app may deploy it to production: latest release, green `main`, no open incident, no destructive migration, at most 2 a day. Anything that can't be read goes to a person. In `human` mode it does nothing | `gate-deploy.yml`, `tools/gates/decide-deploy.sh` |
| Circuit breaker | An open issue labelled `autonomy-paused` makes every gate `human`, whatever the flag says. A rollback of a deploy the gatekeeper started opens one; so does a red `main` that began with a gatekeeper merge (under 24 hours old) and 2 reverts on `main` within 7 days. Closing it resumes autonomy, and commits from before the closing never open another | `tools/gates/circuit-breaker.sh`, `effective-mode.sh`, `gather-breaker-facts.sh`, `decide-breaker.sh`, `open-breaker-issue.sh`, run by `breaker-watch.yml` after each CI and Security run on `main` (its hourly schedule is only a backup, and GitHub starts it far less than hourly: once on its first day) |
| Kill switch | `AGENTS_ENABLED=false`. Stops the agents and the spec and merge gates, not the deploy gate: open an `autonomy-paused` issue for that | repository variable |

## GitHub Free on a private repository (fallback)

GitHub Free does not offer branch protection, rulesets or environment reviewers on private
repositories. With `repo_is_public = false` (for example a private copy), these compensating
controls apply instead:

| Missing platform control | Compensating control |
|---|---|
| Branch protection on `main` | Agents never receive a way to push to `main` (hooks, deny rules, branch-only allow-lists); `guard-main.yml` opens an incident issue for any commit on `main` that did not come from a merged PR |
| Required status checks | Reviewers do not merge red PRs (policy); `guard-main.yml` makes violations visible |
| Environment required reviewers | `deploy.yml` and `iac.yml` check `PROD_APPROVERS` themselves; production also requires a successful staging deploy of the same commit |
| Actions approving PRs | Disabled by Terraform (`can_approve_pull_request_reviews = false`) |

Setting `repo_is_public = true` in Terraform switches on the real protections (ruleset with
required checks and reviews, environment reviewers) and turns `guard-main` off.

## GitHub Free on a public repository (current)

The repo is public, so `repo_is_public = true` (the default). Change visibility only through
this variable: a visibility change in the GitHub UI is undone by the next `terraform apply`.

- **Ruleset on `main`:** PR only, no force-push or deletion, linear history, one code-owner
  approval (last push approved, stale reviews dismissed, threads resolved), and the required
  checks in `infra/modules/github/variables.tf`.
- **Admin bypass, PR-only:** GitHub never counts a PR author's own approval. With one human
  maintainer, that would block every PR they open, including release-please PRs made with
  their token. So repository admins may bypass the rules **only by merging a PR**, never by
  pushing to `main`. Agents run as the Claude GitHub App or `GITHUB_TOKEN`, neither of which is
  an admin, so agent PRs still need the code owner's approval and every check. Policy:
  admins don't merge red PRs. Remove the bypass (`bypass_actors` in the ruleset) once a second
  maintainer can review.
- **Invariant:** no agent workflow holds an admin token. Workflows use the Claude GitHub App or
  `GITHUB_TOKEN`. A Claude Code session that a maintainer drives with their own token (as in
  this repo's setup) acts *as* that maintainer: it may merge only what the maintainer asked
  it to, and never a red PR.
- **Environment reviewers:** off in this repo ([ADR 0009](../adr/0009-unattended-production-deploys.md)). The workflows
  still check that whoever starts a production deploy or an apply is in `PROD_APPROVERS`. The Terraform default is on.
- `guard-main.yml` is off (`GUARD_MAIN_ENABLED=false`): the ruleset enforces what it detected.

## Secrets

- Secrets live only in GitHub Actions secrets and are injected only into the jobs that need
  them. Agent jobs receive just the Claude token.
- No secrets in code, tests, logs or comments: Gitleaks (CI and pre-commit), the
  `block-secrets` hook, and GitHub push protection when public.
- Tokens are fine-grained, repo-scoped and expire. Rotation: [../runbooks/rotate-tokens.md](../runbooks/rotate-tokens.md).
- Cloud credentials use OIDC where the provider supports it (Sigstore signing, the Claude
  GitHub App token).

## Supply chain

- Every GitHub Action is pinned to a commit SHA; Dependabot proposes updates. The review agent skips those PRs, so a
  maintainer compares each one with its official source before merging.
- Dependencies are scanned (OSV-Scanner, Trivy); code is scanned (Semgrep, SpotBugs with
  FindSecBugs); Terraform and the Dockerfile are scanned (Trivy).
- Release images get build provenance, an SPDX SBOM (attached to the release and attested),
  and a keyless cosign signature. `deploy.yml` verifies the signature against this repo's
  release workflow and deploys by digest, never by tag.

## Audit trail

| Question | Where to look |
|---|---|
| Who asked for this change and why? | The issue and its spec in `specs/` |
| What did the agent do? | The agent's workflow run log and its PR or comment |
| Who approved it? | PR merge event (Gate 2); spec PR merge (Gate 1) |
| What is running in production, and who put it there? | *Deployments* for the `production` environment; the deploy run's actor |
| Did anyone bypass review? | `guard-main` incident issues (`needs-human`) |

## Data and intellectual property

- Agents send repository content (code, issues, logs) to Anthropic's API under your Claude
  plan's terms. Do not put customer data, credentials or regulated data in issues or code.
- For commercial use at scale, prefer an organisation plan with the data-handling terms your
  legal team requires, and review which repositories the Claude GitHub App can access.
- Generated code is reviewed and merged by a person, who is accountable for it like any other
  contribution.

## Risk register (short)

| Risk | Mitigation |
|---|---|
| Prompt injection through issue or PR text | Trusted-author triggers, allow-lists, hooks, no secrets, human merge |
| Agent weakens a test or gate | `CLAUDE.md` rule, protected `config/`, reviewer checks, CODEOWNERS on guardrail paths |
| Runaway cost or loops | Timeouts, concurrency groups, three-attempt CI-fix limit, kill switch, weekly metrics |
| Compromised dependency or action | SHA pinning, Dependabot, scanners, signed images |
| Direct push to `main` (private repo) | guard-main incident + hooks; rulesets once public |
