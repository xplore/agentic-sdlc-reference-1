---
name: review
description: Review a pull request (or the current branch) against CLAUDE.md, the ADRs and its spec, including test coverage of acceptance criteria and a security pass when relevant.
---

Act as the `reviewer` agent defined in `.claude/agents/reviewer.md` for the pull request given
in the arguments ($ARGUMENTS), or for the current branch's diff against `main` if none is given.
When run locally, print the review instead of posting it, unless asked to post.
