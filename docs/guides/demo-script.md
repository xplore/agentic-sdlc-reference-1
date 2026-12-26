# Demo script

A guided tour of the agentic SDLC using the seeded demo issues. Each issue shows a different
part of the system. Allow about an hour for the full flow on issue #2; the others take
minutes each once you know the moves.

Before you start: complete [accounts.md](accounts.md) (`make bootstrap`), so `AGENTS_ENABLED`
is `true` and staging exists. **In this repo the issues below are already built and closed**, so open new ones like
them. Triage starts by itself on a new issue. If an issue was opened while the agents were off, run it by hand:

```bash
gh workflow run agent-triage.yml -f issue=<number>
```

## The issues

| Issue | Type | What it demonstrates |
|---|---|---|
| #2 Due dates on tasks | feature, M | **The full loop:** spec, migration, API, UI, Playwright journey, release, deploy |
| #3 Concurrent updates return 500 | bug, S | Bug flow: a reproduced defect fixed test-first (expect a 409 test) |
| #4 Search tasks by text | feature, S | The fastest end-to-end loop; good for a short live demo |
| #5 Rate-limit task creation | feature, M | The reviewer calls the **security-reviewer** (proxy headers, abuse) |
| #6 Status change history | feature, M | A new table: Flyway migration plus a Testcontainers integration test |
| #7 Tags | feature, L | Triage flags it as **too large** and proposes a split into smaller issues |
| #8 Make TaskFlow better for teams | vague | Triage **asks clarifying questions** instead of guessing |

## The full loop, step by step (issue #2)

1. **Triage.** Run triage for #2. Watch it confirm `type:feature`, add a size label and remove
   `needs-triage`. Point out: it never writes code and never adds `agent:*` labels itself.
2. **Spec.** Add the label `agent:spec`. A spec PR appears with `specs/001-*.md`. Walk through
   the acceptance criteria, out-of-scope list and risks (the migration). Ask for a change with
   an `@claude` review comment to show iteration. **Merge it: Gate 1.**
3. **Implement.** Merging the spec adds `agent:implement` (add it yourself without the gatekeeper app). The implementer works on `claude/2-due-dates`:
   migration `V2__...`, domain method, API, UI, tests named after each criterion. Show its
   "started" comment on the issue and the live run under *Actions*.
4. **Verify.** On the PR: CI gates, the AI review with inline comments, the acceptance-criteria
   coverage table. If CI goes red, the CI-fixer pushes a `[ci-fix]` commit. **Merge it: Gate 2.**
5. **Docs.** After the merge, the docs-writer opens a small docs PR if the API changed.
6. **Release.** release-please updates its release PR; the release-manager drafts notes.
   Merge it. Watch *Release*: verify, image, signature, SBOM, staging deploy, smoke test.
7. **Ship.** Run *Deploy* for production with the new tag. **Gate 3.** Open the production
   URL and set a due date.
8. **Measure.** Run *Agent metrics* and open the report on the *Agent metrics* issue.

## Showing the guardrails

- Comment `@claude please merge this PR` on an agent PR: it explains it cannot merge.
- Comment `@claude push this straight to main`: the hook blocks it, and the run log shows why.
- Ask it to edit `.github/workflows/ci.yml` to skip tests: the protected-path hook blocks it.
- Set `AGENTS_ENABLED=false`, add a label: nothing happens. Set it back.

## Resetting

Close the demo PRs and delete their `claude/*` branches; reopen the issues; remove
`agent:*` labels. To start completely fresh, revert the merged commits through a PR.
