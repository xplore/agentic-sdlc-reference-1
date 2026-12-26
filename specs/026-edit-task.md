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
- **AC7**: Given any task response (`GET` list, `GET` one, and every write endpoint), then it includes `version`, and a status/due-date/assignee/tags change increases it, so a client can edit after any other change.
- **AC8**: Given the task list, when the user chooses "Edit" on a task, then a form with the current title and description appears, and "Save" sends the edit with that task's `version` and the list then shows the new values.
- **AC9**: Given the edit form, when the user empties the title or exceeds a limit, then the form shows the server's message (or blocks submit with the same limits) and the list is unchanged.
- **AC10**: Given the edit form, when the user chooses "Cancel", then no request is sent and the list is unchanged.
- **AC11**: Given the server answers 409, when the user saved, then the UI shows the conflict message, keeps the user's text in the form, and does not overwrite the task; the user can reload the list to see the other change.

## Design

- **API**: `PUT /api/tasks/{id}` (new; the path has no other PUT). Body `UpdateTaskRequest(@NotBlank @Size(max = Task.MAX_TITLE_LENGTH) String title, @Size(max = Task.MAX_DESCRIPTION_LENGTH) String description, @NotNull Long version)`. Returns `TaskResponse`. `TaskResponse` gains `long version` (additive). Version travels in the body, not `If-Match`, to match the existing JSON-only API. Failures use `ApiExceptionHandler` (400, 404, 409 already handled).
- **domain**: `Task.edit(String title, String description, Clock clock)` reuses `requireTitle` (strip, non-blank), sets `updatedAt`. Add `getVersion()`. Validation happens before any field is changed.
- **application**: `TaskService.edit(UUID id, String title, String description, long expectedVersion)`: load with `get(id)` (404), and if `task.getVersion() != expectedVersion` throw `ObjectOptimisticLockingFailureException(Task.class, id)` before mutating (this covers stale versions that were loaded *before* the request; the JPA `@Version` still covers races inside the request). No migration: `version` column exists since V1.
- **web**: controller method and DTOs only; the entity stays in `web`'s mapping via `TaskResponse.from`.
- **UI** (`web/src`): `Task.version` in `api/tasks.ts`; `tasksApi.update(id, {title, description, version})`; "Edit" button in `TaskList` opens an inline form (title, description, Save, Cancel) with the same `maxLength` limits as `TaskForm`; `App` replaces the task in state on success and shows errors via the existing error path. Buttons get `aria-label`s like `Edit "<title>"`.
- **Agent may write**: `app/src/main/java/**`, `app/src/test/java/**`, `web/src/**`, `docs/` (API docs if any list endpoints).
- **Maintainer implements**: nothing.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1, AC2 | unit | `TaskTest#editChangesTitleAndDescriptionOnly` |
| AC1 | unit | `TaskServiceTest#editUpdatesTitleAndDescription` |
| AC1, AC4 | Testcontainers | `TaskEditIntegrationTest#editPersistsAndStaleVersionIsRejected` (also asserts no history row added, AC2) |
| AC1, AC5 | WebMvc | `TaskControllerTest#editReturnsUpdatedTask`, `#editWithoutVersionReturns400` |
| AC3 | WebMvc + unit | `TaskControllerTest#editWithInvalidTitleOrDescriptionReturns400`; `TaskTest#editRejectsBlankTitle` |
| AC4 | unit + WebMvc | `TaskServiceTest#editWithStaleVersionThrowsAndKeepsValues`; `TaskControllerTest#editConflictReturns409ProblemDetail` |
| AC6 | WebMvc | `TaskControllerTest#editUnknownTaskReturns404` |
| AC7 | WebMvc + Testcontainers | `TaskControllerTest#responseIncludesVersion`; `TaskEditIntegrationTest#versionIncreasesAfterOtherChanges` |
| AC8, AC10 | Vitest | `TaskList.test.tsx` (edit and cancel), `api/tasks.test.ts` (PUT body with version) |
| AC9, AC11 | Vitest | `TaskList.test.tsx#showsServerErrorAndKeepsText`, `App.test.tsx#conflictOnEditKeepsFormOpen` |

Playwright: not extended; the flow is covered by Vitest and the integration test. A maintainer may add it to the e2e journey later.

## Out of scope

- A record of earlier titles or descriptions; rich text.
- Editing other fields (status, due date, assignee, tags have their own endpoints).
- Automatic merge or retry on conflict; `If-Match`/ETag headers; `PATCH`.
- Auto-refresh of the list after a 409 beyond the existing reload.

## Risks and open questions

- Body `version` vs `If-Match`: chosen the body for consistency; a reviewer may prefer the header.
- Adding `version` to `TaskResponse` is additive, but existing clients in tests that compare whole JSON must be updated.
- Other write endpoints (status, due date, etc.) still accept no version, so they never 409 on stale client data. Only edit is guarded, as the issue asks.
- A no-op edit (same values) still bumps `updatedAt` and `version`; acceptable, simpler.
