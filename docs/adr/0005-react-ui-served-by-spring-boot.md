# ADR 0005: React UI built by Maven and served by Spring Boot

Status: Accepted

## Context

The demo needs a UI to show user-visible changes, but a second deployable would double the
hosting, pipelines and versioning on a free tier.

## Decision

A React + TypeScript app (Vite) in `web/` is built by Maven (frontend-maven-plugin, pinned
Node) into the Spring Boot jar and served from the same origin. Lint (oxlint), format
(Prettier) and tests (Vitest, Testing Library) run inside `./mvnw verify`; Playwright for Java
tests the whole stack.

## Consequences

- Positive: one artifact, one image, one deploy, no CORS; one command is the definition of green.
- Negative: UI and API release together; a large UI team would want independent deploys.

## Alternatives considered

- Separate static hosting for the UI: more moving parts for no gain here.
- Server-side templates: simpler, but less representative of modern front ends.
