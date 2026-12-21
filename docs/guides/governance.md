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
| 3. Production | *Ship this release now?* | Someone in `PROD_APPROVERS` | `deploy.yml` approver check + staging-first check (+ environment reviewers when public) |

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
| Kill switch | `AGENTS_ENABLED=false` | repository variable |

## GitHub Free on a private repository

GitHub Free does not offer branch protection, rulesets or environment reviewers on private
repositories. Until this repo is public, these compensating controls apply:

| Missing platform control | Compensating control |
|---|---|
| Branch protection on `main` | Agents never receive a way to push to `main` (hooks, deny rules, branch-only allow-lists); `guard-main.yml` opens an incident issue for any commit on `main` that did not come from a merged PR |
| Required status checks | Reviewers do not merge red PRs (policy); `guard-main.yml` makes violations visible |
| Environment required reviewers | `deploy.yml` and `iac.yml` check `PROD_APPROVERS` themselves; production also requires a successful staging deploy of the same commit |
| Actions approving PRs | Disabled by Terraform (`can_approve_pull_request_reviews = false`) |

Setting `repo_is_public = true` in Terraform switches on the real protections (ruleset with
required checks and reviews, environment reviewers) and turns `guard-main` off.

## Secrets

- Secrets live only in GitHub Actions secrets and are injected only into the jobs that need
  them. Agent jobs receive just the Claude token.
- No secrets in code, tests, logs or comments: Gitleaks (CI and pre-commit), the
  `block-secrets` hook, and GitHub push protection when public.
- Tokens are fine-grained, repo-scoped and expire. Rotation: [../runbooks/rotate-tokens.md](../runbooks/rotate-tokens.md).
- Cloud credentials use OIDC where the provider supports it (Sigstore signing, the Claude
  GitHub App token).

## Supply chain

- Every GitHub Action is pinned to a commit SHA; Dependabot proposes updates.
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
