# LinkedIn: post and project entry

Draft for when the project is complete and the repo is public. Replace the `[...]` placeholders with real links and numbers from the finished demo before posting.

---

## 1. LinkedIn post

**I built a reference project for an AI-agent-driven software lifecycle. Here's what it taught me.**

AI coding agents can now write code, tests, specs and release notes. The hard question for engineering leaders isn't *"can agents write code?"* but *"how do we let them do it safely, at team scale?"*

So I built **agentic-sdlc-reference-1**: an open, working reference where AI agents (Claude Code) plan, build, test, review, document and release a small Java + React app, and humans stay in charge of intent and risk.

**5 key concepts of an agentic SDLC:**

**1. Humans own intent and risk; agents own the toil.**
Agents do the repetitive work. People approve at three gates: the spec, the merge, and the production deploy. Autonomy is something you grant step by step, not a switch you flip.

**2. Spec-driven development.**
Every change starts as an issue, then becomes a written spec with acceptance criteria *before* any code exists. A clear spec is the best prompt you can give an agent, and it's what reviewers check the result against.

**3. Deterministic gates beat AI opinions.**
Build, tests, coverage, architecture rules (ArchUnit) and security scans are hard blockers. AI review is useful but only advisory. If a rule matters, encode it so the build fails, not so an agent "should remember" it.

**4. Least-privilege agents with layered guardrails.**
Ten role-scoped agents (triage, spec, implementer, reviewer, security, release…), each with its own tool allow-list, file scope and token permissions. They can't push to main, merge, deploy or read deploy secrets, and one variable switches them all off.

**5. Context and infrastructure as code.**
CLAUDE.md, architecture decision records (ADRs), specs, agent definitions and Terraform all live in the repo and are reviewed like code. Agents are only as good as the context you give them, so version it.

**What you can learn from the project:**
→ How an issue becomes a production release with agents doing most of the work, step by step
→ How to wire Claude Code agents into GitHub Actions with least-privilege permissions
→ What a "quality gate" stack looks like for Java/Spring Boot + React (JUnit, Testcontainers, ArchUnit, JaCoCo, Playwright, Semgrep, Trivy, signed images)
→ How to manage repo governance and hosting with Terraform
→ How to measure it: DORA metrics plus agent metrics such as PR acceptance rate and rework rate
→ A phased plan for rolling this out in your own organization

Everything runs on free tiers, plus a Claude subscription.

Repo: [link]
Architecture diagrams & docs: [link]

What would you add to an agentic SDLC? I'd especially like to hear from teams already running agents in CI.

#AgenticAI #SoftwareEngineering #SDLC #DevOps #AIEngineering #PlatformEngineering #Java #ClaudeCode

---

## 2. LinkedIn "Projects" section entry

**Project name:** Agentic SDLC Reference Platform (agentic-sdlc-reference-1)

**Description** (under LinkedIn's 2,000-character limit):

A working reference implementation of an AI-agent-driven software development lifecycle. Claude Code agents triage issues, write specs, implement features, add tests, review code, update docs and prepare releases for a sample Java 21 / Spring Boot + React application. Humans approve at three gates: the spec, the merge, and the production deploy.

Key practices demonstrated:
• Spec-driven development: issue → approved spec with acceptance criteria → code
• Ten role-scoped, least-privilege agents with tool allow-lists, hooks and a global kill switch
• Deterministic quality gates: JUnit, Testcontainers, ArchUnit architecture rules, JaCoCo coverage, Playwright E2E, Semgrep, Gitleaks, OSV and Trivy scans
• Supply-chain security: SBOMs and signed container images
• Infrastructure as code: Terraform for GitHub governance, Render hosting and Sentry
• Context as code: CLAUDE.md, ADRs, specs and agent definitions versioned with the code
• Observability feeding back into planning, with DORA and agent metrics
• Documentation as code, with colour-coded architecture diagrams and Word copies

Stack: Java 21, Spring Boot, React/TypeScript, PostgreSQL, Maven, GitHub Actions, Claude Code, Terraform, Docker, Render.

**Skills to tag:** Agentic AI · Software Development Life Cycle (SDLC) · DevOps · Continuous Integration and Continuous Delivery (CI/CD) · Spring Boot · Terraform · Software Architecture · AI Engineering

**Media to attach:** `docs/architecture/rendered/01-ecosystem-overview.png` and `02-change-lifecycle.png`.
