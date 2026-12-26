# Developer guide: working with the agents

Agents do the typing; people decide what to build, review the result and own the outcome.
This guide is the day-to-day workflow for both.

## The workflow in one table

| Step | You do | The agents do | Gate |
|---|---|---|---|
| 1. Ask | Open an issue from the *Feature* or *Bug* template | *triage* labels it, sizes it, finds duplicates, asks questions | |
| 2. Specify | Add the label `agent:spec` | *spec-writer* opens a PR with `specs/NNN-*.md` | **Gate 1:** you review and merge the spec |
| 3. Build | Nothing: merging the spec adds `agent:implement`. Without the gatekeeper app, add it yourself | *implementer* builds it on `claude/<issue>-<slug>` and opens a PR | |
| 4. Verify | Read the CI results and the AI review | CI runs every gate; *reviewer* comments inline; *ci-fixer* repairs failures (max 3) | **Gate 2:** a CODEOWNER merges |
| 5. Release | Merge the release PR when you want to ship | release-please and *release-manager* prepare it; the pipeline signs and deploys to staging | |
| 6. Ship | Run *Deploy* for production | | **Gate 3:** an approver deploys |

## Writing an issue an agent can act on

Good issues have a **user**, a **goal** and **observable outcomes**:

> As a user I want to give a task a due date so that I can see what is overdue.
> - A task can have an optional due date (a date, no time).
> - Overdue, not-done tasks are highlighted in the list.
> - The API rejects due dates more than 5 years away.

Avoid solution-only issues ("add a column"), several features in one issue, and anything you
could not test. If the spec-writer has to guess, it asks instead; answer in the issue and
re-add the label.

## Reviewing a spec (Gate 1)

The spec is the cheapest place to catch a mistake. Check that:

- every acceptance criterion is **testable** and the set is **complete**;
- the *Out of scope* list matches what you expect;
- the design fits the architecture (`CLAUDE.md`, `docs/adr/`) and names the layers it touches;
- risks (migrations, security, performance) are named.

Request changes on the spec PR with comments; mention `@claude` to have it revise them.

## Reviewing an agent's pull request (Gate 2)

Treat it like a pull request from a fast, literal-minded new colleague:

1. **Does it do what the spec says, and only that?** Unrequested extras are a reason to ask
   for removal.
2. **Do the tests prove each acceptance criterion?** The reviewer and test-engineer map them;
   check their mapping rather than trusting it.
3. **Read the diff**, especially migrations, security-relevant code and anything in the AI
   review marked as a concern.
4. Ask for changes with `@claude <what to change>` in a review comment.

Never merge with red checks, and never weaken a gate to get green (see `CLAUDE.md`).

## Using Claude Code on your laptop

The repo carries its own configuration, so local sessions follow the same rules as CI:
`CLAUDE.md`, the subagents in `.claude/agents/`, the permission rules and hooks in
`.claude/settings.json`.

| Command | Does |
|---|---|
| `/spec 42` | Writes the spec for issue 42 and opens a spec PR |
| `/implement 42` | Implements the merged spec for issue 42 and opens a PR |
| `/review` | Reviews your current branch against `main` (prints, does not post) |
| `/review 57` | Reviews pull request 57 |

Hooks will stop you, too, from pushing to `main` or editing guardrail files; that is by design.
A maintainer who really needs to change `.github/`, `.claude/`, `infra/` or `config/` sets
`ALLOW_GUARDRAIL_EDITS=1` for that one session and gets the change reviewed by a CODEOWNER.

## Talking to the agents on GitHub

- `@claude` in an issue or PR comment starts an interactive agent with the same guardrails.
  It can answer questions, explain code, or push fixes to a `claude/*` branch.
- Only owners, members and collaborators can trigger agents. Comments from others are ignored.

## When *not* to use an agent

- Exploratory or ambiguous work where the hard part is deciding what to build.
- Security-critical code paths (authentication, cryptography, payment). Let agents assist,
  but have a person write and own the change.
- Large refactors across many modules. Split them into small specs first.
- Incidents in progress. Follow [../runbooks/incident.md](../runbooks/incident.md); agents can
  investigate but never act on production.

## Local development without agents

```bash
make verify                     # every gate, exactly as CI runs it
./mvnw -q spotless:apply -pl app   # fix Java formatting
cd web && npm run format        # fix UI formatting
make up && make e2e             # full stack + browser tests
```

Database reads are bounded by the PostgreSQL `socketTimeout` (8 s, `application.yml`), and
Flyway shares that DataSource: a migration step over 8 s needs a raised socketTimeout or a
separate Flyway connection.

Commits use Conventional Commits (`feat(api): ...`, `fix(ui): ...`), because release-please
builds the changelog and the version from them.
