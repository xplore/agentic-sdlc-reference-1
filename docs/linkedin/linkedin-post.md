# LinkedIn showcase kit

Everything needed to present this project on LinkedIn. Copy each part into LinkedIn as written:
LinkedIn does not allow tools to edit a member's profile, so the owner adds it by hand (about
five minutes). The text uses plain, international English: short sentences, no idioms, and
no country-specific references.

| Asset | File | Where it goes |
|---|---|---|
| Carousel (10 slides, PDF) | [`agentic-sdlc-carousel.pdf`](agentic-sdlc-carousel.pdf) | Post (as a document), Projects media, Featured |
| Slide images (PNG) | [`carousel/slide-01.png` … `slide-10.png`](carousel/) | Projects media (if you prefer images) |
| Slide source | [`carousel/carousel.html`](carousel/carousel.html) | Rebuild with `tools/docs/build-carousel.sh` |

Links used below:

- Repository: https://github.com/xplore/agentic-sdlc-reference-1
- Live demo: https://taskflow-production.onrender.com (free hosting: the first visit can take up to a minute while it wakes up)

---

## 1. Profile → Projects

**Add profile section → Recommended → Add projects**

**Project name**

```
Agentic SDLC Reference Platform: AI agents with human approval gates
```

**Start date:** December 2026 · **End date:** tick "I am currently working on this project"

**Associated with:** leave empty, or choose your current position

**Project URL** (if your profile shows the field) or **Media → Add link:** the repository link above

**Description** (about 1,560 characters; LinkedIn allows 2,000)

```
An open, working reference for an AI-agent-driven software lifecycle. Claude Code agents triage issues, write specs, implement features, test, review, fix failed builds, write docs and prepare releases for a Java 21 + React application. People stay in charge at three gates: approving the spec, merging the code and releasing to production.

What it demonstrates:
• Spec-driven development: every change goes from issue to approved spec (acceptance criteria and test plan) to code
• 10 least-privilege agents, each with its own tools, file scope and permissions, plus hooks and a single kill switch
• Deterministic quality gates: JUnit, Testcontainers, ArchUnit, JaCoCo coverage, Playwright, SonarCloud, Semgrep, Gitleaks, OSV-Scanner and Trivy
• Supply-chain security: SBOMs, signed container images, deploy by digest, staging smoke test before production
• Infrastructure as code: Terraform manages GitHub governance, hosting and error monitoring
• Context as code: CLAUDE.md, architecture decision records, specs and agent definitions are reviewed like code
• Documentation: 6 colour-coded architecture diagrams, guides, runbooks and a lessons-learned report

Results so far: 9 signed releases and 28 merged pull requests, half of them written by agents. The human gates caught two rate-limit bypasses (one in a PR the AI reviewer had called "looks good") and tests that would never have run.

Stack: Java 21, Spring Boot, React, TypeScript, PostgreSQL, Maven, GitHub Actions, Claude Code, Terraform, Docker, Render. Runs on free tiers plus one Claude subscription.
```

**Skills** (pick the ones LinkedIn offers): Agentic AI · Software Development Life Cycle (SDLC) ·
DevOps · CI/CD · Software Architecture · Spring Boot · Terraform · Generative AI

**Media:** upload `agentic-sdlc-carousel.pdf` (title: "How the agentic SDLC works: 10 slides"),
or slides 01, 03, 04 and 07 as images.

---

## 2. Profile → Featured

**Add profile section → Recommended → Add featured**

1. **Add a link:** the repository. Title: `Agentic SDLC reference (open source)`. Description:
   `AI agents build and ship a real app; humans approve the spec, the merge and production.`
2. **Add a post:** the post from section 3, once it is published. A post with a document
   carousel shows its first slide in Featured.

---

## 3. The post (with the carousel)

**Start a post → More (+) → Add a document** → upload `agentic-sdlc-carousel.pdf`, title it
`Agentic SDLC: how AI agents and humans ship together`. Paste this text (about 1,910 characters;
the limit is 3,000). Post on a weekday morning in your main audience's time zone.

```
AI agents can write code. The harder question for engineering leaders is how to let them do it safely, at team scale.

I built an open reference project to answer that with a working system, not slides: Claude Code agents plan, build, test, review and release a real Java + React application, and people approve at three gates.

5 ideas that made it work:

1. Humans own intent and risk; agents own the repetitive work.
People approve the spec, the merge and the production release. Autonomy is granted step by step.

2. Spec first, code second.
Every change starts as a written spec with acceptance criteria and a test plan. A clear spec is the best prompt for an agent, and the standard a reviewer checks against.

3. Deterministic gates decide, AI review advises.
Tests, coverage, architecture rules and security scans fail the build. In this project the AI reviewer called a pull request "looks good" although it contained a rate-limit bypass. A human caught it (PR #35).

4. Least privilege for every agent.
10 agents, each with one job, its own tools and its own permissions. None can push to main, merge, deploy or read secrets, and one switch turns them all off.

5. Context and infrastructure as code.
Project rules, decision records, specs, agent definitions and Terraform live in the repository and are reviewed like code.

As of December 2026: 9 signed releases, 28 merged pull requests (half written by agents), on free tiers plus one Claude subscription.

The repository has everything: agents and guardrails, workflows, Terraform, 6 architecture diagrams, guides, a lessons-learned report, and a spec your own agent can use to rebuild the whole setup.

Repository: https://github.com/xplore/agentic-sdlc-reference-1

What would you add to an agentic software lifecycle? I would especially like to hear from teams already running agents in CI.

#AgenticAI #SoftwareEngineering #DevOps #AIEngineering #PlatformEngineering #ClaudeCode #Java
```

**After posting:** add the link to the repository as the first comment as well; some readers look
there. Reply to early comments within the first hour; it helps the post reach more people.

---

## 4. Optional: headline and About

**Headline addition** (keep your current title first):

```
… | Building agentic software delivery: AI agents with human approval gates
```

**One paragraph for About:**

```
Recently I built an open reference for an AI-agent-driven software lifecycle: Claude Code agents write specs, code, tests and releases, while people approve the spec, the merge and the production release. It runs end to end on free tiers, and everything, from guardrails to Terraform, is public: github.com/xplore/agentic-sdlc-reference-1
```

---

## Keeping it accurate

The numbers above were taken from the repository on 2026-12-23 (releases, merged pull requests
and their authors). Update them before posting if more releases have shipped. Slide 8 of the
carousel uses the same numbers: edit `carousel/carousel.html` and run
`tools/docs/build-carousel.sh`.
