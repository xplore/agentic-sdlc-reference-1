# Spec NNN: <title>

| | |
|---|---|
| Issue | #<number> |
| Status | Approved when this file is on `main` (merging its PR is Gate 1) |
| Author | <agent or person> |

## Problem

<Who has what problem, and why it matters. One paragraph.>

## Acceptance criteria

<Each criterion must be testable. These become test names.>

- **AC1**: Given <context>, when <action>, then <observable result>.
- **AC2**: ...

## Design

<API changes (method, path, request/response), data model and migration, UI changes,
which layers change. Follow CLAUDE.md architecture rules.>

- **Agent may write**: <paths>
- **Maintainer implements**: <changes under `.github/`, `.claude/`, `infra/`, `config/`, and which of
  them must land first; or "nothing">

## Test plan

<Every test must be able to run somewhere. Agents have no Docker, no secrets and no access to the
deployed app, and can't run shell scripts: tests that need those run in a CI job (say which) or by a maintainer.>

| AC | Test type | Where |
|---|---|---|
| AC1 | unit / WebMvc / Testcontainers / Vitest / Playwright | `ClassName#method` |

## Out of scope

- <Explicitly excluded work>

## Risks and open questions

- <Security, data migration, performance, anything a reviewer must decide>
