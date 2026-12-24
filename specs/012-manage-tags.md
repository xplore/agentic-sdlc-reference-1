# Spec 012: Manage tags: rename and delete (API and page)

| | |
|---|---|
| Issue | #54 (part of #7) |
| Status | Draft |
| Author | Spec agent |

## Problem

Tags are created on first use (spec 010) and can be filtered by (spec 011), but typos and unused tags can't be cleaned up. This slice lets users list tags with their usage, rename them everywhere and delete them. Colours and autocomplete are other issues (#55, #56).

## Acceptance criteria

Tag rules from spec 010 apply to new names (trimmed, 1–30 code points, no control characters, unique ignoring case).

- **AC1**: Given tags `Backend` (2 tasks), `api` (1 task) and `old` (0 tasks), when `GET /api/tags`, then `200` with `[{id,name,taskCount}]` ordered by name ignoring case, including `old` with `taskCount` 0.
- **AC2**: Given no tags, when `GET /api/tags`, then `200` with `[]`.
- **AC3**: Given a tag on several tasks, when `PUT /api/tags/{id}` with `{"name":"Server"}`, then `200` with `{id,name:"Server",taskCount}` and every task that had it now shows `Server` (same tag id).
- **AC4**: Given the name is surrounded by whitespace (`" Server "`), then it is stored trimmed.
- **AC5**: Given another tag whose name equals the new name ignoring case (rename `api` to `BACKEND`), then `409` `application/problem+json` and nothing changes.
- **AC6**: Given a rename that differs from the tag's own name only by case (`backend` → `Backend`) or not at all, then `200` and the new spelling is stored (no false conflict).
- **AC7**: Given a new name that is blank, longer than 30 code points (31 rejected, 30 accepted), contains a control character, or is missing/`null`, then `400` `application/problem+json` and nothing changes.
- **AC8**: Given an unknown tag id, when renaming or deleting, then `404` `application/problem+json`.
- **AC9**: Given a tag used by tasks, when `DELETE /api/tags/{id}`, then `204`, the tag is gone from `GET /api/tags`, every task still exists with its other tags, and the deleted tag is no longer on any task.
- **AC10**: Given a deleted tag's name, when a task is tagged with that name again, then a new tag is created (new id).
- **AC11**: Given a rename or delete, then task `updatedAt` and `version` are unchanged (tags are not part of the task's own state).
- **AC12**: Given two concurrent renames to the same new name, then one succeeds and the other gets `409` (not `500`).
- **AC13**: Given the "Manage tags" page (reachable from the main page and back), then it lists each tag with its task count, and shows "No tags yet." when empty.
- **AC14**: Given the user edits a tag name and saves, then `PUT /api/tags/{id}` is called and the list shows the new name; given a `409` or `400`, the problem `detail` is shown next to that tag and the old name remains.
- **AC15**: Given the user clicks Delete on a tag, then a confirmation naming the tag and its task count is shown; only after confirming is `DELETE /api/tags/{id}` called and the tag removed from the list; cancelling calls nothing.
- **AC16**: Given the API fails with a non-problem error, then the page shows a generic error and stays usable.

## Design

- **Migration** `V5__tag_task_link_cascade.sql`: drop the `task_tag.tag_id` FK and re-add it `ON DELETE CASCADE` (spec 010 left it without cascade for this slice). V1–V4 untouched. Constraint name is looked up as the Postgres default `task_tag_tag_id_fkey`; implementer verifies.
- **domain**: `Tag.rename(String)` validates via `TagName.normalize`; no setters.
- **persistence**: `TagRepository` gains a projection query `findAllWithTaskCount()` (`select t.id, t.name, count(task)`, left join, order by `lower(name)`). Existing `findByNameIgnoreCase` is used for the conflict check (exclude the same id).
- **application**: new `TagService` (`@Transactional`): `list()`, `rename(long id, String name)`, `delete(long id)`. Unknown id throws a new `TagNotFoundException` (domain, mapped to 404 in `ApiExceptionHandler`). Name conflict throws `TagConflictException` (existing, 409). A `DataIntegrityViolationException` on flush maps to the same 409 for the race (AC12). Tasks are never loaded or saved, so their `version`/`updatedAt` don't change.
- **web**: `TagController` at `/api/tags` (`GET`, `PUT /{id}`, `DELETE /{id}`); `TagDtos`: `TagSummaryResponse(long id, String name, long taskCount)`, `RenameTagRequest(@NotNull String name)`. OpenAPI annotations like `TaskController`. Entities don't leave the layer.
- **UI**: `web/src/api/tags.ts` (list, rename, delete); `components/TagManager.tsx` with a "Manage tags" toggle in `App.tsx` (state switch, no router added). Per-row Rename (inline input, Save/Cancel) and Delete (`window.confirm` replaced by an in-page confirmation for testability). After a rename or delete in the manager, the main list refetches when the user returns so task tags and active tag filters are not stale; an active filter on a deleted/renamed tag is dropped/updated.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1, AC2 | WebMvc | `TagControllerTest#list_returnsTagsWithCounts`, `#list_empty_returnsEmptyArray` |
| AC1 | Testcontainers | `TagManagementIntegrationTest#listCountsTasksPerTagIncludingUnused` |
| AC3, AC4, AC6 | unit | `TagServiceTest#rename_changesNameTrimmed`, `#rename_caseOnlyChange_allowed` |
| AC3, AC11 | Testcontainers | `TagManagementIntegrationTest#renameShowsOnAllTasksWithoutTouchingThem` |
| AC5 | unit + WebMvc | `TagServiceTest#rename_toOtherTagsName_conflicts`; `TagControllerTest#rename_conflict_returns409ProblemDetail` |
| AC7 | unit + WebMvc | `TagNameTest` (existing) + `TagControllerTest#rename_invalid_returns400ProblemDetail` |
| AC8 | WebMvc | `TagControllerTest#rename_unknown_returns404`, `#delete_unknown_returns404` |
| AC9, AC10 | Testcontainers | `TagManagementIntegrationTest#deleteRemovesTagFromTasksButKeepsTasks`, `#deletedNameCreatesNewTag` |
| AC12 | Testcontainers | `TagManagementIntegrationTest#concurrentRenamesToSameNameOneConflicts` |
| AC13–AC16 | Vitest | `TagManager.test.tsx` (`listsTagsWithCounts`, `showsEmptyState`, `renamesTag`, `showsProblemDetailOnConflict`, `deleteNeedsConfirmation`, `cancelDeleteCallsNothing`, `showsGenericErrorOnFailure`); `tags.test.ts` for request shapes |
| UI refresh on return | Vitest | `App.test.tsx#refetchesTasksAfterManagingTags` |
| all | ArchUnit | existing `ArchitectureTest` stays green |

## Out of scope

- Merging two tags, bulk delete, undo, colours, autocomplete (#55, #56).
- Tag permissions, hierarchical tags, creating a tag with no task (`POST /api/tags`).
- Playwright journey extension (not required for this slice).

## Risks and open questions

- **Delete is destructive and immediate** after confirmation; no undo. Reviewer to confirm that is acceptable.
- **Migration** changes an FK on a live table; lock is brief but reviewer should confirm no deploy-time concern.
- **Rename to an existing name returns 409** (no merge), per the issue.
- **Stale task `updatedAt`**: tags renamed in place do not bump affected tasks (AC11); clients caching tasks must refetch.
- **Locale**: case-insensitivity follows spec 010 (`Locale.ROOT` vs Postgres `lower()`).
