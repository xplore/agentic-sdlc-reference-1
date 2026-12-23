# Spec 005: Search tasks by text

| | |
|---|---|
| Issue | #4 |
| Status | Draft |
| Author | Spec agent |

## Problem

With more than a screenful of tasks, finding one means scrolling and reading every title. Users need to type a few letters and see only tasks whose title or description contains them.

## Acceptance criteria

- **AC1**: Given tasks "Write report" and "Book flights", when `GET /api/tasks?q=rep`, then only "Write report" is returned.
- **AC2**: Given a task titled "Write Report", when `q=REPORT` or `q=report`, then it is returned (case-insensitive).
- **AC3**: Given a task whose title does not match but whose description does, when searching for that text, then it is returned. Tasks with a null description are matched on title only and do not error.
- **AC4**: Given tasks with different statuses that all match `q`, when `GET /api/tasks?q=x&status=DONE`, then only matching DONE tasks are returned.
- **AC5**: Given `q` absent, empty (`q=`) or whitespace only, when listing, then the result equals the list without `q` (with or without `status`).
- **AC6**: Given `q` contains `%` or `_` (e.g. `q=50%`), then they are matched literally, not as SQL wildcards.
- **AC7**: Given matches, then results keep the existing order (newest first).
- **AC8**: Given `q` longer than 100 characters, when listing, then 400 `ProblemDetail`.
- **AC9**: Given the UI, when the user types in the search box above the list, then after a debounce (300 ms) a single `GET /api/tasks?q=<text>` is made (text URL-encoded, trimmed) and the list shows the response; typing several characters quickly causes one request, not one per keystroke.
- **AC10**: Given the search box is cleared, then the list is reloaded without `q`. Given no tasks match, the UI shows "No tasks match your search." (distinct from the empty-list message).
- **AC11**: Given a search is active, when the user creates a task, then the list is refreshed from the server so it only shows tasks matching the current search.

## Design

- **No migration.** Substring match is done in SQL with `LIKE`; no index (see risks).
- **persistence** `TaskRepository`: add one `@Query` (JPQL) method, e.g. `search(TaskStatus status, String pattern)`, with `(:status is null or t.status = :status)` and `lower(t.title) like :pattern escape '\'` or `lower(coalesce(t.description, '')) like :pattern escape '\'`, ordered by `createdAt desc`. Postgres cannot infer the type of a null parameter, so pass a non-null pattern and, if the implementer hits this for `status`, use two queries or a `Specification` instead. Existing finder methods stay.
- **application** `TaskService.list(Optional<TaskStatus> status, Optional<String> query)`: trims `query`; blank means no search and uses the existing methods. Otherwise lower-cases it, escapes `\`, `%`, `_`, and wraps in `%...%`. Rejects length > 100 with `IllegalArgumentException` (already mapped to 400). Keep the one-argument `list(status)` overload so existing callers/tests compile.
- **web** `TaskController.list`: add `@RequestParam Optional<String> q`. No DTO change.
- **UI** `api/tasks.ts`: `tasksApi.list(q?: string)` appends `?q=` using `URLSearchParams` only when non-empty. New `TaskSearch` component (labelled input, `type="search"`, aria-label "Search tasks") above the list. `App` holds `query` state, debounces 300 ms, and reloads the list; stale responses are ignored (cancel flag, as in the existing effect). After create while `query` is non-empty, re-fetch with the query instead of prepending. The search box stays mounted while loading so focus is not lost. The UI has no status filter today, so none is added.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1, AC2, AC3, AC7 | Testcontainers | `TaskApiIntegrationTest#searchMatchesTitleOrDescriptionCaseInsensitively` (incl. null description, order) |
| AC4, AC5 | Testcontainers + unit | `TaskApiIntegrationTest#searchCombinesWithStatusFilter`, `TaskServiceTest#blankQueryUsesUnfilteredList` |
| AC6 | Testcontainers + unit | `TaskApiIntegrationTest#searchTreatsWildcardsLiterally`, `TaskServiceTest#escapesLikeWildcards` |
| AC8 | unit + WebMvc | `TaskServiceTest#rejectsOverlongQuery`, `TaskControllerTest#overlongSearchReturns400` |
| AC1, AC4 (contract) | WebMvc | `TaskControllerTest#listPassesQueryAndStatusToService` |
| AC9 | Vitest (fake timers) | `App.test.tsx` "debounces search into one request" , `tasks.test.ts` (`list` builds the URL) |
| AC10 | Vitest | `App.test.tsx` "clearing search reloads all", "shows no-match message" |
| AC11 | Vitest | `App.test.tsx` "refetches after create while searching" |

`ArchitectureTest` must stay green. Playwright journey is not extended.

## Out of scope

- Full-text search, ranking, highlighting, fuzzy/typo matching, search index.
- A status filter control in the UI, pagination, sorting options.
- Persisting the search in the URL.

## Risks and open questions

- **Performance**: `LIKE '%x%'` on `lower(...)` is a sequential scan. Fine for small per-user lists; revisit (trigram index) if tables grow. Reviewer to confirm.
- **Null-parameter typing on PostgreSQL** may force the query shape described in Design; the Testcontainers test guards this.
- **Max length 100** is my choice; the issue states none. Reviewer to confirm.
- Unicode case folding follows the database `lower()` and may differ for some locales.
