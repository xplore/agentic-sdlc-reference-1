# Spec 002: Show a created task exactly once

| | |
|---|---|
| Issue | #14 |
| Status | Draft |
| Author | Spec agent |

## Problem

If a user creates a task before the initial list request has returned, and the server saves the task before answering the list, the list already contains the task. `App.tsx` then prepends the created task again, so it shows twice. This is a real bug on slow connections and the cause of the flaky `TaskFlowE2eIT.userCanCreateProgressAndDeleteATask`.

## Acceptance criteria

- **AC1**: Given the list request is pending and a create request is pending, when the list resolves with the new task and then the create resolves with the same task, then the task is shown exactly once.
- **AC2**: Given the list request is pending and a create request is pending, when the create resolves first and then the list resolves containing the same task, then the task is shown exactly once.
- **AC3**: Given the list is already loaded, when a task is created, then it is shown once at the top of the list (existing behaviour unchanged).
- **AC4**: Given the page has just opened, when the e2e test creates a task, then it first waits for "Loading…" to disappear, and the task is shown exactly once.

## Design

UI only (`web/`). No API, data model or migration change.

- `App.tsx`: add a small helper that adds a task to a list only if no task with the same `id` exists. Use it in `create` (prepend if absent) and when the initial list arrives (merge the loaded list with tasks already in state, de-duplicated by `id`; a task already in state is kept once, so the AC2 order does not lose the created task).
- `TaskFlowE2eIT`: before filling the form, wait until the "Loading…" text is hidden.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1 | Vitest | `web/src/App.test.tsx` "shows a created task once when the list already contains it" |
| AC2 | Vitest | `web/src/App.test.tsx` "shows a created task once when the list resolves after the create" |
| AC3 | Vitest | `web/src/App.test.tsx` (existing create test, must stay green) |
| AC4 | Playwright | `TaskFlowE2eIT#userCanCreateProgressAndDeleteATask` |

## Out of scope

- Server-side changes or idempotent creates.
- Other list/delete races (e.g. a delete racing the initial load).
- Fixing other flaky tests.

## Risks and open questions

- Merge on initial load: a task deleted while the initial list is pending could reappear. This is rare and out of scope. Reviewers should confirm that is acceptable.
- AC4 changes only test synchronisation, not an assertion, so it does not weaken a gate.
