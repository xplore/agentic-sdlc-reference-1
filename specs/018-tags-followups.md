# Spec 018: Tags follow-ups: race test, test gaps, spec housekeeping

| | |
|---|---|
| Issue | #60 (refs #52, #59, #67) |
| Status | Implemented |
| Author | Spec agent |

## Problem

Reviews of the tags work (#59, #67) accepted a set of small follow-ups: a missing real-database test for the concurrent first-use tag path, three test gaps in tag management, a double-click bug in the tag manager UI, and stale spec text. None adds a feature. They close known holes in test coverage and one UI defect.

## Acceptance criteria

- **AC1**: Given no tag `race` exists, when two threads create a task tagged `race` at the same moment (released together by a barrier), then both calls end without a 5xx-class failure (each succeeds, or fails only with `TagConflictException`, which maps to 409), exactly one row named `race` (ignoring case) exists in `tag`, and every task that was created holds that single tag.
- **AC2**: Given the current code, when searching `app/src/main` for callers of each `TagRepository` method, then no method without a caller remains. Today every method has a caller, including `findByNameIgnoreCase` (used by `TagService.rename`), so no repository method is removed. See Risks.
- **AC3**: Given `specs/010-task-tags-api.md`, when its test plan is read, then every test name matches a real method in the code (camelCase, no underscores), e.g. `TaskControllerTest#createWithTagsReturnsTags`.
- **AC4**: Given the `TagManager` page with a rename in flight, when the user clicks Save again, then no second request is sent and Save is disabled until the request settles; the same holds for Confirm delete (a double-click sends one `DELETE`).
- **AC5**: Given a delete or rename request has failed, when it settles, then Save and Confirm delete are enabled again so the user can retry.
- **AC6**: Given a tag on a task, when the tag is deleted, then the task's `version` and `updatedAt` are unchanged (extends `deleteRemovesTagFromTasksButKeepsTasks`; spec 012 AC11).
- **AC7**: Given an existing tag, when renamed to a blank name or to a name containing a control character, then the call is rejected with `IllegalArgumentException` and the stored name is unchanged (alongside the existing 31-code-point case).
- **AC8**: Given `specs/012-manage-tags.md`, then its status line no longer says `Draft`.

## Design

No production behaviour change except AC4/AC5. No migration, no API change.

- **Tests (app)**: `TaskTagsIntegrationTest` gains the race test (AC1), in the same Testcontainers style and with the same `CyclicBarrier` pattern as `TagManagementIntegrationTest#concurrentRenamesToSameNameOneConflicts`. It calls `TaskService.create` from two threads. `TagManagementIntegrationTest` is extended for AC6 and AC7 (service level, like the existing 31-code-point case; the HTTP mapping of 400 is already covered by `TagControllerTest`).
- **UI**: `TagManager.tsx` keeps a `pending` flag (set before the call, cleared in `finally`). While pending, Save and Confirm delete are `disabled`, and the handlers return early. Vitest uses a deferred promise to hold the request open.
- **Docs**: edit spec 010's test-plan names to match the code; set spec 012's status. These edits belong to the implementation PR, not this one.
- Layers and `ArchitectureTest` unaffected.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1 | Testcontainers | `TaskTagsIntegrationTest#concurrentFirstUseCreatesOneTag` |
| AC2 | review (no new test) | Implementer greps each `TagRepository` method and records the result in the PR; unchanged if all are used |
| AC3 | review | PR diff of spec 010; names cross-checked with `grep` against the code |
| AC4 | Vitest | `TagManager.test.tsx#saveIsDisabledWhileRenameInFlight`, `#confirmDeleteIsDisabledWhileDeleteInFlight` (second click: request mock called once) |
| AC5 | Vitest | `TagManager.test.tsx#saveReenabledAfterFailure`, `#confirmDeleteReenabledAfterFailure` |
| AC6 | Testcontainers | `TagManagementIntegrationTest#deleteRemovesTagFromTasksButKeepsTasks` |
| AC7 | Testcontainers | `TagManagementIntegrationTest#renameInvalidLeavesNameUnchanged` (31 code points, blank, control character) |
| AC8 | review | PR diff of spec 012 |

## Out of scope

- Retry/locking changes to production tag creation; the test only verifies today's behaviour. If it exposes a 5xx, the Implementer stops and reports in the issue.
- Removing `findByNameIgnoreCase` or rewriting `rename`'s conflict check.
- Adding `POST`-level HTTP end-to-end tests or Playwright cases.

## Risks and open questions

- **Issue item "remove unused `findByNameIgnoreCase`" is stale**: `TagService.rename` calls it, so removing it would break rename. This spec treats it as already satisfied (AC2). Reviewer to confirm, or ask for a rename-check rewrite as a separate issue.
- **"End-to-end" rename case (comment on #60)**: read as service-level Testcontainers, matching the existing tests. Say so if an HTTP-level `@SpringBootTest` MockMvc test is wanted instead.
- **Spec 012 status**: set to `Implemented` (it shipped in 0.15.0); the issue says only "not Draft". Spec 010 also says `Draft`; the implementer may fix that too, as the same housekeeping.
- **Race test flakiness**: the barrier only aligns thread start, so the real race is probabilistic. The assertions hold either way (one row, no 5xx), so the test never fails spuriously but may not always hit the retry path.
