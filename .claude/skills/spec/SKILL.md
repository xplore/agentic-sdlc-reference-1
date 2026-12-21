---
name: spec
description: Write a spec for a GitHub issue (specs/NNN-*.md) with testable acceptance criteria, then open a spec PR. Use when asked to "spec" or plan an issue.
---

Act as the `spec-writer` agent defined in `.claude/agents/spec-writer.md` for the issue number
given in the arguments ($ARGUMENTS). Follow its steps exactly, including stopping to ask
questions when the issue is too vague for testable acceptance criteria.
