# Spec 010: Tags on tasks (API)

| | |
|---|---|
| Issue | #52 (part of #7) |
| Status | Draft |
| Author | Spec agent |

## Problem

Tasks can't be categorised. This is the first slice of #7: tasks carry tags through the API. Tags are created on first use. UI, filtering, rename/delete, colours and autocomplete are separate issues (#53–#56).

## Acceptance criteria

Tag rules (decided on #7): names are trimmed, 1–30 characters (Unicode code points), no control characters, unique ignoring case; the first spelling used is kept; at most 10 tags per task.

- **AC1**: Given `POST /api/tasks` with `tags: ["Backend","urgent"]`, when it is called, then `201` and the response `tags` contains both as `{id, name}`, ordered by name ignoring case.
- **AC2**: Given `POST /api/tasks` without `tags` (or `null` / `[]`), then the task has `tags: []`. Existing clients keep working.
- **AC3**: Given a task, when `PUT /api/tasks/{id}/tags` is called with `{"tags": [...]}`, then `200` and the task's tags are exactly that set (replace semantics); `{"tags": []}` removes all.
- **AC4**: Given a tag name that does not exist yet, when it is used, then a tag row is created; given an existing tag (any letter case, e.g. "backend" for "Backend"), then that tag is reused (same id) and keeps its original spelling.
- **AC5**: Given a tag removed from a task, when the task is updated, then the tag row still exists and can be reused (same id).
- **AC6**: Given names that differ only by case or surrounding whitespace in one request (`["a"," A "]`), then they count as one tag.
- **AC7**: Given a request with more than 10 distinct tags, then `400` `application/problem+json`; exactly 10 is accepted.
- **AC8**: Given a name that is blank after trimming, longer than 30 code points (31 rejected, 30 accepted), contains a control character, or is `null`, then `400` `application/problem+json`, and no task or tag is created or changed.
- **AC9**: Given `PUT /api/tasks/{id}/tags` for an unknown id, then `404` `application/problem+json`.
- **AC10**: Given any endpoint returning a task (`GET` list, `GET` by id, `POST`, status/due-date `PUT`), then the response includes `tags` (`[]` when none).
- **AC11**: Given a task is deleted, then its task–tag links are deleted (no FK error); the tags remain.
- **AC12**: Given tasks that existed before the migration, then they work unchanged with `tags: []`.

## Design

- **Migration** `V4__create_tags.sql`: `tag(id BIGINT GENERATED ALWAYS AS IDENTITY PK, name VARCHAR(30) NOT NULL)` with `UNIQUE INDEX ux_tag_name_lower ON tag (lower(name))`; `task_tag(task_id UUID NOT NULL REFERENCES task(id) ON DELETE CASCADE, tag_id BIGINT NOT NULL REFERENCES tag(id), PRIMARY KEY (task_id, tag_id))` plus index on `tag_id`. V1–V3 untouched. (`tag_id` has no cascade yet: tag deletion belongs to a later slice.)
- **domain**: entity `Tag` (name, id; static factory). A small `TagName` normaliser (trim, code-point length, `Character.isISOControl`) throws `IllegalArgumentException`, which `ApiExceptionHandler` already maps to 400. `Task` gets a `Set<Tag>` (`@ManyToMany`, join table `task_tag`) changed only through `task.replaceTags(Set<Tag>, Clock)`, which enforces max 10 and bumps `updatedAt`. Case-insensitive key is `name.toLowerCase(Locale.ROOT)`.
- **persistence**: `TagRepository.findByNameIgnoreCase(String)` / `findByNameLowerIn` (lower-cased keys).
- **application**: `TaskService.create(title, description, dueDate, List<String> tags)` and `replaceTags(UUID, List<String>)`: normalise, dedupe by lower-case key (first occurrence wins), validate count and names *before* touching the DB, look up or create tags, then set them. One transaction; failure leaves nothing behind.
- **web**: `CreateTaskRequest` gains optional `List<String> tags`; new `UpdateTagsRequest(List<String> tags)` (`@NotNull`); `PUT /api/tasks/{id}/tags`; `TaskResponse` gains `List<TagResponse> tags` where `TagResponse(long id, String name)`. Add OpenAPI annotations like existing endpoints. Entities stay in the web layer boundary (mapped to DTOs).
- Avoid N+1 on the list endpoint (fetch tags with the tasks, e.g. `@EntityGraph` or batch fetch).
- No UI change.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1, AC2, AC10 | WebMvc | `TaskControllerTest#create_withTags_returnsTags`, `#create_withoutTags_returnsEmptyList`, `#responsesIncludeTags` |
| AC3, AC9 | WebMvc | `TaskControllerTest#replaceTags_returnsNewSet`, `#replaceTags_unknownTask_returns404` |
| AC4, AC5, AC6 | unit | `TaskServiceTest#reusesExistingTagIgnoringCase`, `#removingTagKeepsIt`, `#duplicatesInRequestCollapse` |
| AC7, AC8 | unit | `TagNameTest#rejectsBlankTooLongControlAndNull`, `#acceptsBoundary30`; `TaskTest#replaceTags_rejectsMoreThan10` |
| AC7, AC8 | WebMvc | `TaskControllerTest#tags_invalid_returns400ProblemDetail` |
| AC4, AC5, AC8, AC11 | Testcontainers | `TaskTagsIntegrationTest#createsTagOnFirstUse`, `#caseInsensitiveUniqueness`, `#removedTagSurvives`, `#invalidRequestPersistsNothing`, `#deletingTaskKeepsTags` |
| AC12 | Testcontainers | `TaskTagsIntegrationTest#existingTasksHaveNoTags` (migrate to V3, insert task via SQL, migrate to latest) |
| all | ArchUnit | existing `ArchitectureTest` stays green |

## Out of scope

- UI, filter by tag, rename/delete tags, colours, autocomplete, a `GET /api/tags` endpoint (#53–#56).
- Tag permissions, hierarchical tags.
- Changing title/description through a general update endpoint (none exists today).

## Risks and open questions

- **API shape (reviewer decides)**: the issue says "created or updated", but only status and due date have update endpoints. This spec adds `PUT /api/tasks/{id}/tags` (replace semantics) in the existing style rather than a general `PATCH`.
- **Duplicates count**: duplicates are collapsed before the 10-tag limit is applied (AC6/AC7), not rejected.
- **Concurrent first use**: two requests creating the same new tag race on the unique index; one gets a constraint violation. Proposed: retry the lookup once, else 409 via a conflict handler. Reviewer to confirm that is acceptable.
- **Locale**: case-insensitivity uses `Locale.ROOT` lower-casing, matching Postgres `lower()` only for common cases (e.g. Turkish dotless i); accepted.
