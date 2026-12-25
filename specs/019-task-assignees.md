# Spec 019: Task assignees (display name, no accounts)

| | |
|---|---|
| Issue | #8 |
| Status | Implemented |
| Author | Spec agent |

## Problem

TaskFlow can't say who is working on a task, so a team can't split work or see what is theirs. This first "teams" slice adds an optional assignee stored as a display name. There are no user accounts (decided in #8), so the name is free text, not an identity.

## Acceptance criteria

Name rules: trimmed, 1 to 40 code points, no control characters. Blank (after trim) or `null` means unassigned.

- **AC1**: Given `POST /api/tasks` with `assignee: "  Ana  "`, then `201` and the response has `assignee: "Ana"`. Without `assignee`, or with `null` or `"   "`, the response has `assignee: null`.
- **AC2**: Given a task, when `PUT /api/tasks/{id}/assignee` with `{"assignee":"Ben"}`, then `200` and the task shows `Ben`; a second call with `"Cy"` changes it; `{"assignee":null}` or a blank value clears it. `updatedAt` changes only when the value changes.
- **AC3**: Given an assignee of 41 code points, or one containing a control character, on create or `PUT .../assignee`, then `400` `application/problem+json` and nothing is stored. Exactly 40 code points (including a multi-code-point emoji name) is accepted.
- **AC4**: Given `PUT .../assignee` for an unknown task, then `404` ProblemDetail.
- **AC5**: Given any task endpoint (list, get, create, change status/due date/tags), then the response includes `assignee`.
- **AC6**: Given tasks assigned to `Ana`, `ana`, `Ben` and one unassigned, when `GET /api/tasks?assignee=ANA`, then only the two Ana tasks return, newest first (ignoring case, value trimmed).
- **AC7**: Given `GET /api/tasks?assignee=` (empty or only blanks), then only unassigned tasks return. The filter value is stripped first (`String.strip`); if it is empty after stripping, it means unassigned. A value that still contains a control character after stripping is invalid (AC9), not unassigned. With the parameter absent, the list is unfiltered.
- **AC8**: Given an assignee filter combined with `status`, `tag` and `q`, then results satisfy all of them (AND), with no duplicate tasks.
- **AC9**: Given an assignee filter value that is, after being stripped first (`String.strip`, see AC7), still over 40 code points or still containing a control character, then it is invalid and the response is `200` with `[]` (not an error). A value that is empty after stripping is not invalid; it means unassigned (AC7). `%` and `_` match literally (equality, not LIKE).
- **AC10**: Given the migration runs on a database with existing tasks, then they all have `assignee` null and remain readable.
- **AC11**: Given the UI list, then each task shows its assignee (e.g. "Assigned to Ana"); an unassigned task shows "Unassigned".
- **AC12**: Given the task form, when the user enters an assignee and submits, then the create request includes it; when left blank, it sends `null`. The input has `maxLength` 40.
- **AC13**: Given a listed task, when the user edits its assignee in the list and saves, then `PUT /api/tasks/{id}/assignee` is sent and the list shows the new value; clearing the field unassigns it. A `400` shows the error message and keeps the old value.
- **AC14**: Given the assignee filter control (a text input labelled "Filter by assignee" plus an "Unassigned" toggle), when the user types a name, then the list is re-fetched with `assignee=<encoded name>` (debounced like search, together with the current `q`, tags and status filters). The "Unassigned" toggle sends `assignee=`. The toggle and the text input are mutually exclusive: turning the toggle on clears and disables the text input, and turning it off re-enables the input, still empty. Clearing the control removes the parameter.
- **AC15**: Given an active assignee filter matching no tasks, then the UI shows "No tasks match the assignee filter." and the control stays visible. Creating a task re-fetches with the current filter.

## Design

- **Migration** `V7__add_task_assignee.sql`: `ALTER TABLE task ADD COLUMN assignee VARCHAR(40)` (nullable, no default; PostgreSQL counts characters, not bytes, so this matches the 40 code point limit, like `VARCHAR(30)` for tags in V4. The domain validates first). Add an index on `lower(assignee)`.
- **domain**: `AssigneeName.normalize(String)` (like `TagName`) returns the trimmed name or `null` for blank, or throws `IllegalArgumentException`. `Task` gets an `assignee` field, a `Task.create(..., assignee, clock)` overload, `changeAssignee(String, Clock)` (no-op if unchanged) and a getter. No setters.
- **application**: `TaskService.create(..., tags, assignee)` (existing overloads delegate with `null`); `changeAssignee(id, name)`; `list(status, query, tags, Optional<String> assignee)`, where an empty Optional means no filter and a blank value means unassigned. The existing overloads delegate. A new Specification `TaskSpecifications.hasAssignee(lowerCaseName)` (`lower(assignee) = ?`) and `isUnassigned()` compose with the existing specs, so the Specification path is used whenever an assignee filter is present. Invalid filter values yield an empty result (AC9) without a DB hit for names that can't exist.
- **web**: `CreateTaskRequest` gains `String assignee` (the length check is done in the domain, counting code points, since `@Size` counts UTF-16 units); new `UpdateAssigneeRequest(String assignee)`; `TaskResponse` gains `assignee`. `PUT /api/tasks/{id}/assignee` follows the existing per-field PUT pattern. `list` gets `@RequestParam Optional<String> assignee`; note that Spring turns `assignee=` into an empty string, which must be passed through as "unassigned" and not treated as absent. Add OpenAPI docs. The existing `IllegalArgumentException` handler returns the 400.
- **UI**: `Task` gets `assignee: string | null`; `tasksApi.create` and `list({q, tags, assignee})` plus `tasksApi.setAssignee(id, name)`. New `AssigneeFilter` component; `TaskList` shows and edits the assignee; `TaskForm` gets an input. `App` holds the `assignee` filter state and uses the same request-sequence guard as the other filters.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1, AC5 | WebMvc | `TaskControllerTest#createTrimsAndReturnsAssignee`, `#responsesIncludeAssignee` |
| AC2 | unit + Testcontainers | `TaskTest#changeAssigneeUpdatesTimestampOnlyOnChange`, `TaskApiIntegrationTest#assigneeCanBeSetChangedAndCleared` |
| AC3 | unit + WebMvc | `AssigneeNameTest#rejectsOver40CodePointsAndControlChars`, `#acceptsExactly40CodePoints`, `TaskControllerTest#invalidAssigneeReturns400ProblemDetail` |
| AC4 | WebMvc | `TaskControllerTest#assigneeUnknownTaskReturns404` |
| AC6, AC7, AC9 | Testcontainers | `TaskApiIntegrationTest#assigneeFilterIgnoresCase`, `#emptyAssigneeFilterReturnsUnassigned`, `#invalidAssigneeFilterReturnsEmpty` |
| AC6, AC7 (contract) | WebMvc | `TaskControllerTest#listPassesAssigneeFilterToService`, `#emptyAssigneeParamMeansUnassigned` |
| AC8 | Testcontainers | `TaskApiIntegrationTest#assigneeCombinesWithStatusTagAndSearch` |
| AC10 | Testcontainers | `AssigneeMigrationIntegrationTest#existingTasksBecomeUnassigned` (migrate to V6, insert, migrate to V7) |
| AC11 | Vitest | `TaskList.test.tsx` "shows assignee or Unassigned" |
| AC12 | Vitest | `TaskForm.test.tsx` "sends assignee on create" |
| AC13 | Vitest | `TaskList.test.tsx` "edits and clears assignee", "shows error on 400" |
| AC14, AC15 | Vitest | `App.test.tsx` "filters by assignee", "unassigned toggle", "no assignee match message"; `tasks.test.ts` (URL building) |

`ArchitectureTest` must stay green. Playwright journey is not extended.

## Delivery

The implementation is two PRs, in this order:

1. **API PR** (AC1 to AC10): `Refs #8`.
2. **UI PR** (AC11 to AC15): `Closes #8`.

## Out of scope

- User accounts, authentication, permissions, "my tasks", notifications, comments, shared boards or projects.
- Multiple assignees per task, an assignee list or autocomplete, renaming a person across tasks, history of assignee changes.

## Risks and open questions

- **Free text is not an identity (reviewer decides)**: "Ana" and "Ana S." are different people to the system, and any visitor can assign anyone. A later accounts feature will need a data migration from these names.
- **Update API shape**: I chose `PUT /{id}/assignee`, like the other per-field endpoints, since there is no general task update. A single `PATCH` would be a different design.
- **Empty `assignee=` means "unassigned"**, as the issue says. Clients can't tell it apart from a forgotten value; the OpenAPI docs must say so.
- **Case-insensitive matching** uses `lower()` with `Locale.ROOT`, as tags do. Names stay stored as typed, and the first spelling is not canonicalised.
- **Size**: the UI part (inline edit and filter) is the bulk of the change. If it goes over about 400 lines, the implementer should split it into an API PR and a UI PR.
