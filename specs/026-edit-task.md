# Spec 026: Edit a task's title and description

| | |
|---|---|
| Issue | #181 |
| Status | Approved when this file is on `main` (merging its PR is Gate 1) |
| Author | Spec agent |

## Problem

Users can't correct a task's title or description after creating it. They have to delete it and create it again, which loses its status history, tags, due date and assignee. They need to edit both fields in the UI and through the API, without overwriting a concurrent change by someone else.

## Acceptance criteria

- **AC1**: Given an existing task, when `PUT /api/tasks/{id}` is called with a valid `title`, `description` and the task's current `version`, then the response is 200 with the new title (stripped) and description, a changed `updatedAt` and a higher `version`.
- **AC2**: Given that edit, then status, tags, due date, assignee and `createdAt` are unchanged, and no status-history entry is added.
- **AC3**: Given a blank or missing title, a title over 200 characters, or a description over 2000 characters, when the edit is sent, then the response is 400 `application/problem+json` with the same constraints as `POST /api/tasks` (same `Task.MAX_*` constants, blank title rejected), and the task is unchanged.
- **AC4**: Given a `version` that is not the task's current one (someone saved in between), when the edit is sent, then the response is 409 `application/problem+json` with the existing fixed conflict detail, and title and description are not overwritten.
- **AC5**: Given a missing `version`, when the edit is sent, then the response is 400 and nothing changes.
- **AC6**: Given an unknown task id, when the edit is sent, then the response is 404 `application/problem+json`.
- **AC7**: Given any task response (`GET` list, `GET` one, and every write endpoint), then it includes `version`, and a status/due-date/assignee/tags change increases it.
- **AC8**: Given the task list, when the user chooses "Edit" on a task, then a form with the current title and description appears, and "Save" sends the edit with the `version` the task had **when the form was opened**, even if the list was refetched (after a create or a filter change) while the form was open. After a successful save the list shows the new values.
- **AC9**: Given the edit form, when the user empties the title or exceeds a limit, then the form shows the server's message (or blocks submit with the same limits) and the list is unchanged.
- **AC10**: Given the edit form, when the user chooses "Cancel", then no request is sent and the list is unchanged.
- **AC11**: Given the server answers 409, when the user saved, then the form keeps the user's text and shows the conflict message together with a "Reload" button, and the task is not overwritten. No request is made until the user presses "Reload". "Reload" refetches the list with the current search text, filters and sort, and closes the form, so the next edit starts from the latest version.
- **AC12**: Given the edit form is open, when the list is refetched, then the text the user typed is kept. If the task is not in the refetched list, the form closes with it.
- **AC13**: Given a task is being edited, then that task's other controls (status, due date, assignee, tags) are not shown, so the user's own changes cannot raise the version and cause a 409. Other tasks keep their controls.
- **AC14**: Given a successful edit, when a search is active, then the list is refetched (as `create` does), because the new title or description may no longer match the search text. When no search is active, the task is replaced in place and no list request is made.
- **AC15**: Given an edit where `description` is missing, `null` or empty, then the description is cleared and the response is 200. The edit form can do this by emptying the description field.
- **AC16**: Given the edit form of task A is open, then the "Edit" buttons of the other tasks are disabled, so the text typed for A is not lost. After "Cancel" or a successful save, they are enabled again.

## Design

- **API**: `PUT /api/tasks/{id}` (new; the path has no other PUT). Body `UpdateTaskRequest(@NotBlank @Size(max = Task.MAX_TITLE_LENGTH) String title, @Size(max = Task.MAX_DESCRIPTION_LENGTH) String description, @NotNull Long version)`. Returns `TaskResponse`. `TaskResponse` gains `long version` (additive). Version travels in the body, not `If-Match`, to match the existing JSON-only API. Failures use `ApiExceptionHandler` (400, 404, 409 already handled).
- **Description**: optional; a missing, `null` or empty value clears it (AC15). The form sends an empty string when the field is emptied.
- **domain**: `Task.edit(String title, String description, Clock clock)` reuses `requireTitle` (strip, non-blank), sets `updatedAt`. Add `getVersion()`. Validation happens before any field is changed.
- **application**: `TaskService.edit(UUID id, String title, String description, long expectedVersion)`: load with `get(id)` (404), and if `task.getVersion() != expectedVersion` throw `ObjectOptimisticLockingFailureException(Task.class, id)` before mutating (this covers versions that were already stale before the request; the JPA `@Version` still covers races inside the request). No migration: `version` column exists since V1.
- **web**: controller method and DTOs only; the entity stays in `web`'s mapping via `TaskResponse.from`.
- **UI** (`web/src`): `Task.version` in `api/tasks.ts`; `tasksApi.update(id, {title, description, version})`; "Edit" button in `TaskList` opens an inline form (title, description, Save, Cancel) with the same `maxLength` limits as `TaskForm`. Buttons get `aria-label`s like `Edit "<title>"`.
  - **Version sent (AC8, AC4)**: opening the form stores a snapshot `{id, version, title, description}` in the edit state. "Save" sends the snapshot's `version`, never the version of the task currently in the list.
  - **Refetch (AC12)**: the edit state is keyed by task id and is independent of the list, so a refetch does not reset typed text. If the id is missing from the refetched list, the edit state is cleared.
  - **Controls (AC13)**: `TaskList` hides the status, due date, assignee and tag controls of the task being edited.
  - **409 (AC11)**: the form keeps its text and shows the conflict message with a "Reload" button. "Reload" calls the existing `reload` in `App` (current search, tags, assignee, sort) and clears the edit state. Nothing is requested before the press.
  - **Success (AC14)**: replace the task in state first; then, if a search is active (`searched` is non-empty), call `reload()` (as `changeDueDate` does), so a failed refetch still shows the saved task and the page error. Without a search, no list request is made.
  - **One form at a time (AC16)**: while an edit state exists, `TaskList` renders "Edit" on the other tasks as `disabled`. Other errors use the existing error path.
- **Agent may write**: `app/src/main/java/**`, `app/src/test/java/**`, `web/src/**`, `docs/`: none (no document lists the endpoints).
- **Maintainer implements**: nothing.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1, AC2 | unit | `TaskTest#editChangesTitleAndDescriptionOnly` |
| AC1 | unit | `TaskServiceTest#editUpdatesTitleAndDescription` |
| AC1, AC2 | Testcontainers | `TaskEditIntegrationTest#editPersistsAndAddsNoHistoryRow` |
| AC4 | Testcontainers | `TaskEditIntegrationTest#editWithAlreadyStaleVersionIsRejected` (version read, another edit saved, then this edit sent: 409, values kept) |
| AC4 | Testcontainers | `TaskEditIntegrationTest#twoConcurrentEditsWithSameVersionOneWins` (both pass the service pre-check, the JPA `@Version` rejects one: one 200, one 409, stored values are the winner's) |
| AC1, AC5 | WebMvc | `TaskControllerTest#editReturnsUpdatedTask`, `#editWithoutVersionReturns400` |
| AC3 | WebMvc + unit | `TaskControllerTest#editWithBlankTitleReturns400`, `#editWithMissingTitleReturns400`, `#editWithTooLongTitleOrDescriptionReturns400`; `TaskTest#editRejectsBlankTitle` |
| AC4 | unit + WebMvc | `TaskServiceTest#editWithStaleVersionThrowsAndKeepsValues`; `TaskControllerTest#editConflictReturns409ProblemDetail` |
| AC6 | WebMvc | `TaskControllerTest#editUnknownTaskReturns404` |
| AC7 | WebMvc + Testcontainers | `TaskControllerTest#responseIncludesVersion`; `TaskEditIntegrationTest#versionIncreasesAfterOtherChanges` |
| AC15 | WebMvc + unit | `TaskControllerTest#editWithMissingNullOrEmptyDescriptionClearsIt`; `TaskTest#editClearsDescriptionWhenEmpty` |
| AC8, AC10 | Vitest | `TaskList.test.tsx#editFormShowsCurrentValues`, `#cancelSendsNoRequest`; `api/tasks.test.ts#updateSendsPutWithVersion` |
| AC8, AC4 | Vitest | `App.test.tsx#saveSendsVersionFromWhenFormWasOpened` (list refetched with a newer version while the form is open; the PUT still carries the old version) |
| AC9 | Vitest | `TaskList.test.tsx#showsServerErrorAndKeepsText` |
| AC11 | Vitest | `App.test.tsx#conflictKeepsTextAndShowsReloadButton`, `#conflictMakesNoListRequestUntilReloadPressed`, `#reloadAfterConflictRefetchesWithCurrentFiltersAndClosesForm` |
| AC12 | Vitest | `App.test.tsx#refetchKeepsTypedTextInEditForm`, `#refetchWithoutTheTaskClosesEditForm` |
| AC13 | Vitest | `TaskList.test.tsx#hidesOtherControlsOfTheTaskBeingEdited` (other tasks keep theirs) |
| AC14 | Vitest | `App.test.tsx#editWithActiveSearchRefetchesList`, `#editWithoutSearchReplacesTaskInPlaceWithoutListRequest`, `#editWithActiveSearchShowsSavedTitleWhenRefetchFails` |
| AC16 | Vitest | `TaskList.edit.test.tsx#disablesEditOnOtherTasksWhileAFormIsOpen`, `#reenablesEditAfterCancel`, `#reenablesEditAfterSave` |

Playwright: not extended; the flow is covered by Vitest and the integration test. A maintainer may add it to the e2e journey later.

## Out of scope

- A record of earlier titles or descriptions; rich text.
- Editing other fields (status, due date, assignee, tags have their own endpoints).
- Automatic merge or retry on conflict; `If-Match`/ETag headers; `PATCH`.
- Automatic list refresh after a 409; the user presses "Reload" (AC11).

## Decisions

- Version in the body, not `If-Match`/ETag: decided, for consistency with the JSON-only API.
- A no-op edit (same values) may raise `updatedAt` and `version`.

## Risks and open questions

- Adding `version` to `TaskResponse` is additive, but existing tests that compare whole JSON must be updated.
- Other write endpoints (status, due date, etc.) still accept no version, so they never 409 on stale client data. Only edit is guarded, as the issue asks. AC13 keeps the user's own changes from conflicting with an open edit.
