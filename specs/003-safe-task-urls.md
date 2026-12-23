# Spec 003: Build task request URLs only from valid task ids

| | |
|---|---|
| Issue | SonarCloud finding on PR #12 (client-side request forgery, API traversal in `web/src/api/tasks.ts`) |
| Status | Implemented (PR #22, follow-up in this PR) |
| Author | Claude Code (written after the fix; see Risks) |

## Problem

The UI put task ids into request paths unchecked (`/api/tasks/${id}/due-date`). Ids come from the
server, but an unexpected value such as `../..` would change which endpoint the browser calls.
SonarCloud rated this a security issue on new code (rating C) when due dates shipped.

## Acceptance criteria

- **AC1**: Given a UUID task id, when the UI changes a task's status, due date or deletes it, then
  the request goes to `/api/tasks/<id>`, `/api/tasks/<id>/status` or `/api/tasks/<id>/due-date`.
- **AC2**: Given an id that is not a UUID (traversal, query string, empty, any other text), when
  a URL is built for it, then building fails with "Invalid task id".
- **AC3**: Given an id that is not a UUID, when any task API call is made with it, then the call
  returns a rejected promise and no request is sent.

## Design

`web/src/api/tasks.ts` gets `taskUrl(id, action?)`, which accepts only UUIDs and encodes the id.
`updateStatus`, `updateDueDate` and `remove` build their URLs with it and are `async`, so a bad
id surfaces as a rejection like any other API error. UI only; no API or schema change.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1 | Vitest | `tasks.test.ts` › builds the URL of a task and of its actions; `App.test.tsx` due-date URL |
| AC2 | Vitest | `tasks.test.ts` › refuses an id that is not a UUID (5 cases) |
| AC3 | Vitest | `tasks.test.ts` › tasksApi with an invalid id › rejects without calling the server |

## Out of scope

- Server-side id validation: the API already parses ids as UUIDs and answers 400 otherwise.

## Risks and open questions

- This spec was written after PR #22 was merged, which breaks CLAUDE.md rule 1 ("no spec, no
  code"). The fix was made directly because the project owner asked for all build and security
  issues to be fixed without waiting for approval; this spec records it for the audit trail.
