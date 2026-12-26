# CLAUDE.md: project context for every agent and every human using Claude Code

TaskFlow is the sample app for an **agentic SDLC reference**. The product is less important
than *how* it is built: small, spec-driven, fully tested changes that pass deterministic gates
and are approved by a human.

## Golden rules (never break these)

1. **No spec, no code.** Implement only what an approved spec in `specs/` describes. If the
   spec is missing, ambiguous or wrong, stop and ask in the issue. Don't guess.
2. **Never push to `main`, never merge, never deploy.** Work on a `claude/<issue>-<slug>`
   branch and open a pull request. Humans merge and approve deploys.
3. **Never weaken a gate.** Don't skip, disable or loosen tests, coverage thresholds,
   Checkstyle/SpotBugs rules, ArchUnit rules or security scans to make a build pass. Fix the code.
4. **Don't touch guardrails.** `.github/`, `.claude/`, `infra/`, `config/`, `CLAUDE.md` and
   `AGENTS.md` are human-owned. Hooks block edits there; propose changes in a comment instead.
5. **No secrets** in code, tests, logs, commits or comments. Configuration comes from env vars.
6. **Stay in scope.** One issue, one spec, one small PR (aim for under 400 changed lines). Note
   unrelated problems as new issues; don't fix them in passing.
7. **When stuck, hand off.** After 3 failed attempts at the same problem, stop, comment what
   you tried, and add the `needs-human` label.

## Stack

| Part | Tech |
|---|---|
| API | Java 21, Spring Boot 4, Spring Data JPA, Flyway, PostgreSQL 16 |
| UI | React + TypeScript (Vite) in `web/`, built by Maven, served by Spring Boot |
| Build | Maven wrapper `./mvnw` (multi-module: `web`, `app`, `e2e`) |
| Tests | JUnit 5, AssertJ, Mockito, Testcontainers, ArchUnit, Vitest + Testing Library, Playwright for Java |
| Infra | Docker, Render, Terraform (`infra/`), GitHub Actions |

## Commands

```bash
./mvnw verify                      # THE definition of green: every gate, UI and API
./mvnw -q spotless:apply -pl app   # fix Java formatting
./mvnw test -pl app -Dtest=TaskServiceTest   # one test class (needs web built once: ./mvnw -q install -pl web -DskipTests)
npm --prefix web test              # UI only; agents may run npm only in this form
npm --prefix web run lint
npm --prefix web run format
npm --prefix web run build         # the only one that checks types
make up && make e2e                # local stack + browser tests (needs Docker)
```

## Architecture (enforced by `ArchitectureTest`)

```
web  ->  application  ->  persistence
  \            \             |
   \            -> domain <--
```

- `domain`: entities and rules. No Spring imports. State changes go through intention-revealing
  methods (`task.changeStatus(...)`), not setters. Validate input *before* constructing objects.
- `application`: use cases (`*Service`), transactions, `Clock` injection for time.
- `persistence`: Spring Data repositories only.
- `web`: controllers + request/response records (`*Dtos`). Entities never leave this layer;
  errors are RFC 9457 `ProblemDetail` via `ApiExceptionHandler`.
- Constructor injection only. No `System.out`: use SLF4J.
- Schema changes: a new Flyway migration `V<n>__<description>.sql`. Never edit an applied one.

## Testing expectations

- Every acceptance criterion in the spec maps to at least one test; name tests after behaviour.
- Unit tests for domain/service logic; `@WebMvcTest` for HTTP contract; one Testcontainers
  integration test per new persistence path; Vitest for UI behaviour; extend the Playwright
  journey only for user-visible flows.
- Line coverage must stay at or above 80% (JaCoCo gate). Aim higher on new code.

## Conventions

- Conventional Commits: `feat(api): add due dates`, `fix(ui): ...`, `test: ...`, `docs: ...`.
- PR title = conventional commit (it becomes the squash commit). Fill in the PR template.
- Branches: `claude/<issue-number>-<short-slug>` for agents, `<user>/<slug>` for humans.
- Java style: google-java-format (Spotless). TypeScript: Prettier + oxlint.
- Prefer clear names over comments; comment the *why*, not the *what*.

## Definition of done

- [ ] Matches the spec's acceptance criteria, nothing more
- [ ] `./mvnw verify` green locally, CI green on the PR
- [ ] Tests added/updated; docs updated if behaviour or API changed (`docs/`, OpenAPI annotations)
- [ ] PR links the issue and spec, and states how it was verified

## Where things are

- `specs/`: one spec per change (`specs/000-template.md`)
- `docs/adr/`: architecture decisions. Read before proposing structural change.
- `docs/guides/`: developer guide, agent playbook, governance
- `AGENTS.md`: which agent does what, and what it may not do
