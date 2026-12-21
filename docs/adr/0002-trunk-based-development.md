# ADR 0002: Trunk-based development with short-lived branches

Status: Accepted

## Context

Agents produce many small changes. Long-lived branches would multiply merge conflicts and
delay integration feedback.

## Decision

`main` is always releasable. Work happens on short-lived branches (`claude/<issue>-<slug>`
for agents, `<user>/<slug>` for people), merged by squash with a Conventional Commit title
that release-please turns into the changelog and the version. PRs aim for under 400 changed
lines; CI warns above 600. Nobody pushes to `main` directly.

## Consequences

- Positive: small reviews, fast feedback, a linear history that maps one commit to one PR.
- Positive: releases are a merge of the release PR, not a branch ceremony.
- Negative: incomplete features must stay hidden (keep them small, or behind configuration).

## Alternatives considered

- GitFlow: release and develop branches add ceremony with no benefit at this size.
