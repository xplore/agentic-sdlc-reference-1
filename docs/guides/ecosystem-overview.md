# Ecosystem overview

How the agentic SDLC in this repository fits together, in one read. Every box in these
diagrams is a real file, workflow or service in the repo.

## Colour key

![Colour key for all diagrams](../architecture/rendered/00-legend.png)

| Colour | Meaning |
|---|---|
| Amber | Humans and the three human approval gates |
| Purple | AI agents (Claude Code) |
| Slate | GitHub platform (issues, PRs, Actions, registry) |
| Green | Deterministic quality gates (build, tests, architecture rules) |
| Pink | Security and supply chain (scans, SBOM, signing) |
| Teal | Infrastructure as code (Terraform) |
| Blue | Runtime and hosting (staging, production) |
| Red | Observability, or a blocked change |

## The loop

![Ecosystem overview: plan, build, verify, release, operate (landscape)](../architecture/rendered/01-ecosystem-overview.png)

1. **Plan.** A person opens an issue. The *triage* agent labels it and asks for anything
   missing. Adding `agent:spec` makes the *spec-writer* turn it into `specs/NNN-*.md`.
   **Gate 1:** a person merges the spec.
2. **Build.** Adding `agent:implement` makes the *implementer* build the spec on a
   `claude/<issue>-<slug>` branch, test-first, and open a pull request.
3. **Verify.** CI runs every deterministic gate (`./mvnw verify`, E2E, Gitleaks, Semgrep, OSV,
   Trivy, hook tests). The *reviewer* agent reviews against `CLAUDE.md`, the ADRs and the spec,
   calling the *test-engineer* and *security-reviewer*. If CI fails, the *ci-fixer* gets three
   attempts, then hands off. **Gate 2:** a CODEOWNER merges.
4. **Release.** release-please keeps a release PR; the *release-manager* drafts the notes.
   Merging it tags `vX.Y.Z`; the image is built, signed with cosign, given an SBOM and
   deployed to staging, then smoke-tested. **Gate 3:** an approver deploys the same signed
   digest to production.
5. **Operate.** Sentry and OpenTelemetry watch production. The *ops-investigator* turns
   problems into issues, which feed back into step 1. The *docs-writer* keeps `docs/` current,
   and a weekly report measures how well the agents are doing.

## One change, end to end

![Change lifecycle sequence (landscape)](../architecture/rendered/02-change-lifecycle.png)

## Pipeline

![CI/CD pipeline (landscape)](../architecture/rendered/03-cicd-pipeline.png)

## Guardrails

![Agent guardrail layers (landscape)](../architecture/rendered/04-agent-guardrails.png)

An agent action has to pass every layer: its prompt, its tool allow-list, the deny rules in
`.claude/settings.json`, the hooks in `.claude/hooks/`, the token permissions of its workflow,
the platform controls (CODEOWNERS, rulesets or their compensating controls) and finally a
person. See [governance.md](governance.md).

## Infrastructure as code

![Infrastructure as code](../architecture/rendered/05-infrastructure-as-code.png)

Terraform in `infra/` owns GitHub governance, Render hosting and the Sentry project. Changes
go through a PR whose plan is posted as a comment; only an approver can apply.
See [iac-guide.md](iac-guide.md).

## Where to go next

| You want to... | Read |
|---|---|
| Set up the accounts and secrets | [accounts.md](accounts.md) |
| Work day to day with the agents | [developer-guide.md](developer-guide.md) |
| Understand or tune an agent | [agent-playbook.md](agent-playbook.md) |
| Review controls and risks | [governance.md](governance.md) |
| Change infrastructure | [iac-guide.md](iac-guide.md) |
| Deploy, roll back, handle an incident | [../runbooks/](../runbooks/) |
| Know why it is built this way | [../adr/](../adr/README.md) |
| Roll this out in your organisation | [rollout-guide.md](rollout-guide.md) |
| Run the demo | [demo-script.md](demo-script.md) |
