# Spec 001: Due dates on tasks, with overdue highlighting

| | |
|---|---|
| Issue | #2 |
| Status | Draft |
| Author | Spec agent |

## Problem

Users cannot say *when* a task is due, so overdue work stays invisible until someone remembers it. A task needs an optional due date (calendar date), and overdue tasks must stand out in the list.

## Acceptance criteria

- **AC1**: Given a valid create request with `dueDate` `2026-12-31`, when `POST /api/tasks`, then 201 and the response contains `dueDate: "2026-12-31"`.
- **AC2**: Given an existing task, when `PUT /api/tasks/{id}/due-date` with a valid date, then 200 and the new date is returned and persisted (set and change).
- **AC3**: Given a task with a due date, when `PUT /api/tasks/{id}/due-date` with `{"dueDate": null}`, then 200 and `dueDate` is null and persisted.
- **AC4**: Given today is 2026-06-15 (fixed `Clock`, UTC), when a task has due date 2026-06-14 and status TODO or IN_PROGRESS, then its response has `overdue: true`.
- **AC5**: Given the same clock, when a task is due 2026-06-14 but DONE, or is due 2026-06-15 (today) or later, or has no due date, then `overdue: false`.
- **AC6**: Given today is 2026-06-15, when a due date later than today + 5 years (2031-06-16) is submitted on create or on `PUT .../due-date`, then 400 `ProblemDetail`, and nothing is saved. Exactly 2031-06-15 is accepted.
- **AC7**: Given a create request without `dueDate`, when it is created and listed, then it behaves as before: `dueDate: null`, `overdue: false`, existing tests unchanged.
- **AC8**: Given a malformed `dueDate` (e.g. `"tomorrow"`), when submitted, then 400 `ProblemDetail`.
- **AC9**: Given `PUT .../due-date` for an unknown id, then 404 `ProblemDetail`.
- **AC10**: Given the task list in the UI, when a task has `overdue: true`, then its row has the `overdue` CSS class and shows visible text "Overdue"; when it has a `dueDate`, the date is shown; tasks without a due date render as today.
- **AC11**: Given the create form, when the user picks a due date and submits, then the date is sent in the create request; the list lets the user change or clear a task's due date, which calls `PUT .../due-date`.

## Design

- **Migration** `V2__add_task_due_date.sql`: `ALTER TABLE task ADD COLUMN due_date DATE;` (nullable; existing rows unaffected).
- **domain** `Task`: field `LocalDate dueDate`; `Task.create(title, description, dueDate, clock)` and `changeDueDate(LocalDate, Clock)` (updates `updatedAt`). Both validate `dueDate` is null or `<= today(clock, UTC) + 5 years`, throwing `IllegalArgumentException` (already mapped to 400). `boolean isOverdue(Clock)`: `dueDate != null && status != DONE && dueDate.isBefore(today)`. Keep the existing `create(title, description, clock)` overload delegating with null so current callers/tests still compile.
- **application** `TaskService`: `create(title, description, dueDate)`, `changeDueDate(id, dueDate)`; overdue is computed with the injected `Clock`, never `LocalDate.now()`. Service exposes it so the web layer needs no clock (e.g. `isOverdue(Task)`); list/get responses are built from it.
- **web** `TaskDtos`: `CreateTaskRequest` gains optional `LocalDate dueDate`; new `UpdateDueDateRequest(LocalDate dueDate)` (null allowed); `TaskResponse` gains `LocalDate dueDate` and `boolean overdue`. New `PUT /api/tasks/{id}/due-date` in `TaskController`. Unparseable dates yield 400 via a `HttpMessageNotReadableException` handling in `ApiExceptionHandler` (ProblemDetail; the base class already does this). Add OpenAPI annotations if present on the endpoints.
- **UI** `api/tasks.ts`: `Task` gains `dueDate: string | null`, `overdue: boolean`; `NewTask.dueDate?`; `tasksApi.updateDueDate`. `TaskForm`: `<input type="date">`. `TaskList`: show date, `overdue` class + "Overdue" text badge (not colour alone), a date input per task to change/clear. Minimal CSS for `.overdue`.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1 | WebMvc + Testcontainers | `TaskControllerTest#createWithDueDateReturnsIt`, `TaskApiIntegrationTest#dueDateRoundTrips` |
| AC2, AC3 | WebMvc + Testcontainers | `TaskControllerTest#setChangeAndClearDueDate`, `TaskApiIntegrationTest#dueDatePersistsAfterUpdateAndClear` |
| AC4, AC5 | unit | `TaskTest#overdueWhen...` (domain, fixed Clock), `TaskServiceTest#overdueUsesInjectedClock` |
| AC6 | unit + WebMvc | `TaskServiceTest#rejectsDueDateBeyondFiveYears` (boundary), `TaskControllerTest#tooFarDueDateReturns400` |
| AC7 | WebMvc + existing tests | `TaskControllerTest#createWithoutDueDateHasNullAndNotOverdue` |
| AC8 | WebMvc | `TaskControllerTest#malformedDueDateReturns400` |
| AC9 | WebMvc | `TaskControllerTest#dueDateUnknownTaskReturns404` |
| AC10, AC11 | Vitest | `App.test.tsx` (overdue row, date shown, create sends date, change/clear calls API) |

Existing `ArchitectureTest` must stay green. Playwright journey is not extended.

## Out of scope

- Reminders, notifications, time of day, per-user time zones, sorting/filtering by due date.
- General task editing (title/description).

## Risks and open questions

- **Endpoint shape**: no task update endpoint exists, so a dedicated `PUT /{id}/due-date` is proposed (mirrors `/status`) rather than a general `PATCH`. Reviewer to confirm.
- **Overdue computed server-side** and returned as `overdue` so the UI never uses browser time. A list left open past midnight UTC goes stale until refreshed.
- **"More than 5 years"** is interpreted as `dueDate > today + 5 years` (calendar years). Past dates are allowed on create/update (backdating is valid, and shows as overdue).
