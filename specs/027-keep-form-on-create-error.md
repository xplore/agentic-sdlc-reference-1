# Spec 027: Keep the new task form's text when saving fails

| | |
|---|---|
| Issue | #193 |
| Status | Approved when this file is on `main` (merging its PR is Gate 1) |
| Author | Spec agent |

## Problem

When creating a task fails (400 rejected value, 429 rate limit, no connection), the page shows the error but the New task form is emptied, so the user loses the title, description, due date, tags and assignee they typed. Cause: `create` in `web/src/App.tsx` runs inside `run`, which catches the error, so `TaskForm` sees a normal return and clears its fields. The user should be able to fix the problem or wait, and press "Add task" again.

## Acceptance criteria

- **AC1**: Given the form is filled in (title, description, due date, tags, assignee), when "Add task" is pressed and `POST /api/tasks` answers 400, then the error message is shown and every field still holds what the user typed.
- **AC2**: Same as AC1 when the answer is 429.
- **AC3**: Same as AC1 when the request fails with a network error (fetch rejects).
- **AC4**: Given a failed create, then "Add task" is enabled again (title non-blank), no task is added to the list, and pressing it again sends the same values in a new request.
- **AC5**: Given a failed create followed by a successful one with the same form, then the task appears, the form is emptied (all five fields), and the error message is gone.
- **AC6**: Given a create that succeeds on the server (201) but the list refetch that follows fails (filters, search or sort are active), then the form is emptied, and the message shown is exactly `Your task was created, but the list could not be refreshed. Reason: <error message>`, where `<error message>` is the message of the refetch error (for example `Failed to fetch`). The message says the task exists and only the list failed, so the user does not add it again.
- **AC7**: Given a successful create without filters, search or sort, then the form is emptied and the task is on top of the list (unchanged behaviour).
- **AC8**: Given a failed create, when the user edits a field, then the other fields are unchanged.
- **AC9**: Given a failed create, then the list on screen (tasks, search text, filters, sort) is unchanged and no list request is made.

## Design

UI only (`web/src`); no API, data or migration change.

- `App.tsx`: `create` no longer goes through `run`. It clears the error, then:
  1. `tasksApi.create(task)` in a try. On failure: `setError(message)` and return `false`.
  2. On success the task is created: add it to state, or refetch when a filter, search or sort is active, as today. If the refetch throws, `setError` with the AC6 message (`Your task was created, but the list could not be refreshed. Reason: ` followed by the error's message). The create error in step 1 keeps the message it has today. Return `true` in both cases (AC6).
- `TaskForm.tsx`: `onCreate` becomes `(task: NewTask) => Promise<boolean>`. The form clears its fields only when it returns `true`. `busy` is reset in `finally` as today, so the button works again after an error (AC4).
- Other actions (`run` for status, due date, delete) are unchanged.
- **Agent may write**: `web/src/App.tsx`, `web/src/components/TaskForm.tsx`, `web/src/**/*.test.tsx`.
- **Maintainer implements**: nothing.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1 | Vitest | `App.test.tsx#keepsAllFieldsWhenCreateIsRejectedWith400` |
| AC2 | Vitest | `App.test.tsx#keepsAllFieldsWhenCreateIsRateLimited` |
| AC3 | Vitest | `App.test.tsx#keepsAllFieldsWhenCreateFailsWithNetworkError` |
| AC4 | Vitest | `App.test.tsx#addTaskIsEnabledAfterFailureAndResendsSameValues` |
| AC5 | Vitest | `App.test.tsx#successAfterFailureClearsFormAndError` |
| AC6 | Vitest | `App.test.tsx#clearsFormWhenTaskIsCreatedButRefetchFails`: asserts the exact AC6 message, that all form fields are empty, and that only one `POST /api/tasks` was sent |
| AC7 | Vitest | `App.test.tsx#clearsFormAfterSuccessfulCreate` |
| AC8 | Vitest | `TaskForm.test.tsx#editingOneFieldAfterFailureKeepsTheOthers` |
| AC9 | Vitest | `App.test.tsx#failedCreateLeavesListUnchangedAndMakesNoListRequest` |
| AC1, AC8 | Vitest | `TaskForm.test.tsx#keepsFieldsWhenOnCreateResolvesFalse`, `#clearsFieldsWhenOnCreateResolvesTrue` |

Playwright: not extended; Vitest covers the behaviour.

## Out of scope

- Retrying automatically, or showing the error next to the form.
- Preserving text typed into the form while the request is in flight (the form clears after success as today).
- Changes to the edit form, rate limiting or API error messages.

## Decisions

- AC6 empties the form when the task exists but the list could not be refreshed, because keeping the text would invite a duplicate. Confirmed by the maintainer at Gate 1.

## Risks and open questions

- Changing the `onCreate` prop type affects any other caller of `TaskForm`; only `App` uses it today.
