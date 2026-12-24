# Spec 011: Filter tasks by tag (API and UI)

| | |
|---|---|
| Issue | #53 (part of #7) |
| Status | Draft |
| Author | Spec agent |

## Problem

Tasks can carry tags (spec 010) but users can't see or use them. This slice lets users find tasks by tag: an API filter and a UI that shows each task's tags and filters by clicking one. Rename/delete, colours and autocomplete are other issues (#54–#56).

## Acceptance criteria

Tag matching ignores case. Filters combine with AND; several tags combine with OR.

- **AC1**: Given tasks tagged `[a]`, `[b]`, `[a,b]` and `[c]`, when `GET /api/tasks?tag=a&tag=b`, then the first three are returned, each once (no duplicates), newest first.
- **AC2**: Given a task tagged "Backend", when `tag=backend` or `tag=BACKEND`, then it is returned.
- **AC3**: Given a tag name nobody has, when filtering by it, then `200` with `[]` (not an error). A name longer than 30 characters also just matches nothing.
- **AC4**: Given tasks of different statuses and texts, when `tag=a&status=DONE&q=rep`, then only DONE tasks tagged `a` that match `rep` are returned.
- **AC5**: Given `tag` absent, or only blank values (`tag=`, `tag=%20`), then the result equals the list without `tag`. Values are trimmed; blank values among real ones are ignored.
- **AC6**: Given a tag value containing a comma (`tag=a%2Cb`), then it is one tag name `a,b`, not split into `a` and `b`. (Control characters can't be in a stored tag, so they match nothing.)
- **AC7**: Given more than 10 distinct tag values (ignoring case), then `400` `application/problem+json`; exactly 10 is accepted. Duplicates collapse first.
- **AC8**: Given any filtered response, then each task still lists all of its tags (the filter doesn't hide a task's other tags).
- **AC9**: Given the UI list, then each task shows its tags as buttons (accessible name = tag name); a task without tags shows none.
- **AC10**: Given the user clicks a tag button, then one request `GET /api/tasks?tag=<name>` is made (URL-encoded; plus the current search text as `q` if any), the list shows the response, and a filter bar shows the active tag(s). Clicking another tag adds it (OR). Clicking an active tag removes it.
- **AC11**: Given an active tag filter, when the user clicks "Clear tag filter", then the filter bar disappears and the list reloads without `tag` (keeping any search text).
- **AC12**: Given an active tag filter that matches no tasks, then the UI shows "No tasks have the selected tags." (distinct from the empty-list and search messages), and the filter bar with its clear control stays visible.
- **AC13**: Given an active tag filter, when the user creates a task or the search text changes, then the list is re-fetched with the current tags (and `q`), so it only shows matching tasks.

## Design

- **No migration.**
- **persistence**: `TaskRepository` also extends `JpaSpecificationExecutor<Task>`. New `TaskSpecifications` (package `persistence`) with `hasAnyTag(Set<String> lowerCaseNames)` = `exists` subquery on `task.tags` with `lower(tag.name) in (...)` (no join, so no duplicates), plus `hasStatus` and `matchesText(pattern)` (same lower/`escape '\'` semantics as the existing JPQL). Existing finder/search methods stay and are used when no tag is given; when tags are present the service composes specs and sorts by `createdAt desc`. Tags are loaded with the tasks as in spec 010 (no N+1).
- **application**: `TaskService.list(Optional<TaskStatus>, Optional<String> query, Collection<String> tags)`; the existing overloads delegate with no tags. Tags are trimmed, blanks dropped, lower-cased with `Locale.ROOT`, de-duplicated; more than 10 throws `IllegalArgumentException` (already mapped to 400). Query validation and escaping are reused unchanged.
- **web**: `TaskController.list` reads repeated `tag` values via `HttpServletRequest.getParameterValues("tag")` (or a `MultiValueMap`) so Spring doesn't split on commas (AC6). No DTO change (`TaskResponse.tags` exists). Add OpenAPI `@Parameter` docs for `tag`.
- **UI**: `tasksApi.list({ q?, tags? })` appends `q` and one `tag=` per tag with `encodeURIComponent`; the existing `list(q?: string)` callers/tests are updated. `TaskList` renders tags as `<button>` chips and takes `onTagClick`. New `TagFilterBar` (shown only when tags are active; lists them, "Clear tag filter" button). `App` holds `activeTags` state; tag clicks fetch immediately (no debounce) using the same request-sequence guard so stale responses are ignored; search and create refetch with `activeTags`. `Task` type gains `tags: {id:number; name:string}[]`.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1, AC2, AC3, AC8 | Testcontainers | `TaskApiIntegrationTest#tagFilterMatchesAnyTagWithoutDuplicates`, `#tagFilterIgnoresCase`, `#unknownTagReturnsEmpty`, `#filteredTasksKeepAllTags` |
| AC4 | Testcontainers | `TaskApiIntegrationTest#tagCombinesWithStatusAndSearch` |
| AC5, AC7 | unit | `TaskServiceTest#blankTagsAreIgnored`, `#rejectsMoreThanTenDistinctTags`, `#acceptsExactlyTenTags`, `#duplicateTagsCollapse` |
| AC6 | WebMvc + Testcontainers | `TaskControllerTest#tagWithCommaIsNotSplit`, `TaskApiIntegrationTest#tagWithCommaMatchesLiterally` |
| AC1, AC4, AC7 (contract) | WebMvc | `TaskControllerTest#listPassesTagsToService`, `#tooManyTagsReturns400ProblemDetail` |
| AC9 | Vitest | `TaskList.test.tsx` "shows tags as buttons" |
| AC10 | Vitest | `App.test.tsx` "clicking a tag filters", "second tag adds, clicking active tag removes"; `tasks.test.ts` (`list` builds URL with encoded `q` and repeated `tag`) |
| AC11, AC12 | Vitest | `App.test.tsx` "clear tag filter reloads", "shows no-tag-match message" |
| AC13 | Vitest | `App.test.tsx` "refetches with tags after create and on search" |

`ArchitectureTest` must stay green. Playwright journey is not extended.

## Out of scope

- Tag autocomplete, `GET /api/tags`, rename/delete, colours (#54–#56); AND-matching of tags; URL persistence of the filter; editing a task's tags in the UI.
- Tag permissions, hierarchical tags.

## Risks and open questions

- **UI "add vs replace" (reviewer decides)**: clicking a second tag adds it (OR), matching the API; the alternative is single-select.
- **Specifications vs more `@Query` methods**: status × text × tag would need 4 more JPQL variants; `JpaSpecificationExecutor` avoids that but introduces a second query style. Existing queries are deliberately left alone.
- **Limit of 10 tag values** mirrors the per-task maximum; it's my choice, as the issue states none.
- **Performance**: `exists` + `lower(name)` uses the `ux_tag_name_lower` index for lookup and `task_tag(tag_id)` index; fine at current scale.
