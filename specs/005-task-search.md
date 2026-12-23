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
- **AC6**: Given `q` contains `%`, `_` or a backslash (e.g. `q=50%`, `q=a_b`, `q=a\b`), then they are matched literally, not as SQL wildcards or escape characters.
- **AC7**: Given matches, then results keep the existing order (newest first).
- **AC8**: Given `q` longer than 100 characters after trimming, when listing, then 400 `ProblemDetail`. "Characters" means Unicode code points (see spec 008). The limit applies to the trimmed value: exactly 100 characters is accepted, 101 is rejected, and surrounding whitespace does not count.
- **AC9**: Given the UI, when the user types in the search box above the list, then after a debounce (300 ms) a single `GET /api/tasks?q=<text>` is made (text URL-encoded, trimmed) and the list shows the response; typing several characters quickly causes one request, not one per keystroke. Debouncing applies to changes after the initial load on mount (the mount load is the normal unfiltered request). A trimmed value equal to the last one searched makes no new request.
- **AC10**: Given the search box is cleared, then the list is reloaded without `q`. Given no tasks match, the UI shows "No tasks match your search." (distinct from the empty-list message).
- **AC11**: Given a search is active, when the user creates a task, then the list is refreshed from the server so it only shows tasks matching the current search.

## Design

- **No migration.** Substring match is done in SQL with `LIKE`; no index (see risks).
- **persistence** `TaskRepository`: add two explicit `@Query` (JPQL) methods: `search(String pattern)` and `searchByStatus(TaskStatus status, String pattern)`. Both match `lower(t.title) like :pattern escape '\'` or `lower(coalesce(t.description, '')) like :pattern escape '\'`, ordered by `createdAt desc`; the second adds `t.status = :status`. There is no `(:status is null ...)` option, so PostgreSQL never has to type a null parameter, and `pattern` is always non-null. Existing finder methods stay.
- **application** `TaskService.list(Optional<TaskStatus> status, Optional<String> query)`: trims `query`; blank means no search and uses the existing methods. Otherwise it rejects a trimmed length > 100 (before escaping, so escape characters do not count), then lower-cases it, escapes `\`, `%`, `_`, wraps in `%...%`, and calls `search` or `searchByStatus` depending on whether a status is present. The rejection is an `IllegalArgumentException` (already mapped to 400). Keep the one-argument `list(status)` overload so existing callers/tests compile.
- **web** `TaskController.list`: add `@RequestParam Optional<String> q`. No DTO change.
- **UI** `api/tasks.ts`: `tasksApi.list(q?: string)` appends `?q=` using `encodeURIComponent` only when non-empty. New `TaskSearch` component (labelled input, `type="search"`, aria-label "Search tasks") above the list. `App` holds `query` state, debounces 300 ms for changes after the initial mount load, skips the request when the trimmed value equals the last one searched, and reloads the list; stale responses are ignored (cancel flag, as in the existing effect). After create while `query` is non-empty, re-fetch with the query instead of prepending. The search box stays mounted while loading so focus is not lost. The UI has no status filter today, so none is added.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1, AC2, AC3, AC7 | Testcontainers | `TaskApiIntegrationTest#searchMatchesTitleOrDescriptionCaseInsensitively` (incl. null description, order) |
| AC4, AC5 | Testcontainers + unit | `TaskApiIntegrationTest#searchCombinesWithStatusFilter`, `TaskServiceTest#blankQueryUsesUnfilteredList` |
| AC6 | Testcontainers + unit | `TaskApiIntegrationTest#searchTreatsWildcardsLiterally` (cases `50%`, `a_b`, `a\b`), `TaskServiceTest#escapesLikeWildcards` (incl. backslash) |
| AC8 | unit + WebMvc | `TaskServiceTest#rejectsOverlongQuery`, `TaskServiceTest#acceptsQueryOfExactlyMaxLength` (100 accepted), `TaskServiceTest#rejectsQueryOneOverMaxLength` (101 rejected), `TaskServiceTest#lengthLimitAppliesAfterTrimming`, `TaskControllerTest#overlongSearchReturns400` |
| AC1, AC4 (contract) | WebMvc | `TaskControllerTest#listPassesQueryAndStatusToService` |
| AC9 | Vitest (fake timers) | `App.test.tsx` "debounces search into one request", "does not refetch when trimmed value is unchanged", `tasks.test.ts` (`list` builds the URL) |
| AC10 | Vitest | `App.test.tsx` "clearing search reloads all", "shows no-match message" |
| AC11 | Vitest | `App.test.tsx` "refetches after create while searching" |

`ArchitectureTest` must stay green. Playwright journey is not extended.

## Out of scope

- Full-text search, ranking, highlighting, fuzzy/typo matching, search index.
- A status filter control in the UI, pagination, sorting options.
- Persisting the search in the URL.

## Risks and open questions

- **Performance**: `LIKE '%x%'` on `lower(...)` is a sequential scan. Fine for small per-user lists; revisit (trigram index) if tables grow. Reviewer to confirm.
- **Null-parameter typing on PostgreSQL** is avoided by design: two explicit repository methods, no nullable parameters. The Testcontainers tests cover both.
- **Max length 100** is my choice; the issue states none. Reviewer to confirm.
- Unicode case folding follows the database `lower()` and may differ for some locales.
