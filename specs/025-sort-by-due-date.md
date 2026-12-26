# Spec 025: Sort the task list by due date

| | |
|---|---|
| Issue | #180 |
| Status | Approved when this file is on `main` (merging its PR is Gate 1) |
| Author | Spec agent |

## Problem

The task list is always newest first, so an urgent task can be far down. Users want to choose between *Newest first* (today's order, the default) and *Due date*, in the UI and through the API.

## Acceptance criteria

- **AC1**: Given tasks with and without a due date, when `GET /api/tasks?sort=DUE_DATE`, then the earliest due date comes first and tasks without a due date come last.
- **AC2**: Given tasks with the same due date (including several without one), when sorted by due date, then they are ordered by `createdAt` descending, then `id`, so repeated calls return the same order.
- **AC3**: Given tasks matching any combination of `status`, `q`, `tag` and `assignee`, when `sort=DUE_DATE` is added, then exactly the same tasks are returned as without `sort`, only reordered.
- **AC4**: Given no `sort`, or `sort=NEWEST`, then the order and the code path are the same as today (newest first). The existing `NEWEST` branches of `TaskService.list` must not change.
- **AC5**: Given an unknown `sort` value (`sort=foo`, `sort=due_date`), then `400` `application/problem+json` (ProblemDetail). An empty `sort=` means "not given": the default order (`NEWEST`) with `200`, the same as an empty `status=` today, because Spring converts an empty string to no value for an enum parameter.
- **AC6**: Given the UI list, then a "Sort by" select offers "Newest first" (selected initially) and "Due date", with accessible name "Sort by".
- **AC7**: Given the user picks "Due date", then one request `GET /api/tasks?sort=DUE_DATE` is made with the current `q`, `tag` and `assignee` filters, and the list shows the response in the server's order.
- **AC8**: Given "Due date" is selected, when the user searches, changes tags or assignee, or creates a task, then the refetch includes `sort=DUE_DATE`. Picking "Newest first" sends no `sort` parameter.
- **AC9**: Given the sort request fails, then the existing error alert shows the message and the previous list stays.
- **AC10**: Given "Due date" is selected, when the user sets, changes or removes a task's due date, then the list is refetched with the current filters and `sort=DUE_DATE` and shows the server's order. With "Newest first" no extra list request is made.

## Design

- **No migration.** `task.due_date` is nullable; no index is added (list is unpaged).
- **application**: new enum `TaskSort { NEWEST, DUE_DATE }`. `TaskService.list(status, query, tags, assignee, TaskSort sort)` is added; the 4-argument overload delegates with `NEWEST`. For `NEWEST` the existing branches run unchanged. For `DUE_DATE` the service always uses `repository.findAll(filterSpec(...), sort)` (an unrestricted spec when there is no filter) with `Sort.by(Order.asc("dueDate").nullsLast(), Order.desc("createdAt"), Order.asc("id"))`. Invalid assignee still returns an empty list before querying.
- **web**: `TaskController.list` gains `@RequestParam Optional<TaskSort> sort` with an OpenAPI `@Parameter` description. Spring's enum conversion failure is already rendered as a 400 ProblemDetail by `ResponseEntityExceptionHandler`; an `ApiExceptionHandler` change is only needed if the test shows otherwise. No DTO change.
- **UI**: `searchUrl`/`tasksApi.list` take `sort?: 'DUE_DATE'` and append `sort=DUE_DATE` only when set. New `SortSelect` component (a labelled `<select>`). `App` keeps the sort in a ref plus state, as for assignee, and passes it in every `list` call (search, `reload`, create refetch). When sorted by due date, create must refetch rather than prepend, since position depends on the due date. Changing the sort calls `reload()`, using the existing request-sequence guard. When sorted by due date, changing or removing a task's due date also refetches (same filters, same request-sequence guard as create); with "Newest first" the task is replaced in place as before.
- **Agent may write**: `app/src/main/java/**/application/TaskSort.java`, `TaskService.java`, `web/TaskController.java`, `web/src/**`, matching tests, `docs/` API notes.
- **Maintainer implements**: nothing.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1, AC2 | Testcontainers | `TaskApiIntegrationTest#sortByDueDateEarliestFirstUndatedLast`, `#sortByDueDateTiesAreStable` |
| AC3 | Testcontainers | `TaskApiIntegrationTest#sortByDueDateKeepsFilters` |
| AC3, AC4 (service) | unit | `TaskServiceTest#dueDateSortUsesFilterSpecWithNullsLast`, `#defaultSortKeepsExistingQueries` |
| AC4, AC5 (contract) | WebMvc | `TaskControllerTest#listWithoutSortUsesNewest`, `#listPassesDueDateSort`, `#unknownSortReturns400ProblemDetail`, `#emptySortUsesDefaultOrder` |
| AC6 | Vitest | `SortSelect.test.tsx` "offers newest first and due date" |
| AC7 | Vitest | `App.test.tsx` "choosing due date refetches with sort and filters"; `tasks.test.ts` (`searchUrl` adds `sort` only for `DUE_DATE`) |
| AC8 | Vitest | `App.test.tsx` "keeps sort on search, tag, assignee and create", "newest first sends no sort" |
| AC9 | Vitest | `App.test.tsx` "shows error and keeps list when sorting fails" |
| AC10 | Vitest | `App.test.tsx` "refetches in server order after changing a due date while sorted", "refetches in server order after removing a due date while sorted", "does not refetch after changing a due date with newest first" |

`ArchitectureTest` must stay green. Playwright journey is not extended.

## Out of scope

- Other sort fields or descending due date, paging, remembering the choice between visits (including URL persistence).
- Any database change or index.

## Decisions

- **Value names**: `NEWEST` and `DUE_DATE`, uppercase like `status`, case-sensitive.
- **Tie-break**: equal due dates fall back to newest first (`createdAt` descending), then `id`.
- **Overdue vs. done tasks**: DONE tasks with early due dates sort first. Not special-cased; users can combine with `status`.

## Risks and open questions

- **`nullsLast` portability**: PostgreSQL already sorts NULLs last ascending, but the explicit order is used so it doesn't depend on the database. Spring Data JPA 4.2.1 supports `nullsLast` for criteria queries.
