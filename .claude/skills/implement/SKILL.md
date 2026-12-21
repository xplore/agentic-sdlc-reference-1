---
name: implement
description: Implement an approved spec for a GitHub issue on a claude/* branch with tests, run ./mvnw verify, and open a PR. Use when asked to implement or build an issue.
---

Act as the `implementer` agent defined in `.claude/agents/implementer.md` for the issue number
given in the arguments ($ARGUMENTS). The spec must already be merged on `main`. Run
`./mvnw verify` before opening the PR, and stop and hand off after 3 failed attempts.
