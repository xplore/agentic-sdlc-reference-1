# Spec 007: Status change history for each task

| | |
|---|---|
| Issue | #6 |
| Status | Draft |
| Author | Spec agent |

## Problem

When a task's status changes, nobody can tell when it moved or from what, so it is hard to understand how work flowed. Every status change should be recorded and visible per task. "Who" is out of scope: there are no users yet.

## Acceptance criteria

- **AC1**: Given a task in `TODO`, when `changeStatus(IN_PROGRESS)` is called through the service, then one history entry is stored with `fromStatus=TODO`, `toStatus=IN_PROGRESS` and `changedAt` = the injected `Clock` instant.
- **AC2**: Given a newly created task, when its history is read, then it has exactly one entry with `fromStatus=null`, `toStatus=TODO` and `changedAt` = creation time.
- **AC3**: Given a task with several status changes, when `GET /api/tasks/{id}/history` is called, then `200` returns a JSON array of `{fromStatus, toStatus, changedAt}` ordered oldest first (creation entry first; ties broken by insertion order).
- **AC4**: Given a status change to the status the task already has, when it is applied, then no history entry is added.
- **AC5**: Given an unknown id, when `GET /api/tasks/{id}/history` is called, then `404` `application/problem+json` (same as other task endpoints).
- **AC6**: Given a task with history, when the task is deleted, then its history rows are deleted too (no orphans, no FK error).
- **AC7**: Given tasks that existed before this migration, when the migration runs, then each gets one creation entry (`fromStatus=null`, `toStatus`=its current status, `changedAt`=its `created_at`).
- **AC8**: Given the task list in the UI, when the user clicks "History" on a task, then its entries are fetched and shown (e.g. "To do → In progress", with time), and clicking again hides them. An empty or failed fetch shows a message, not a crash.
- **AC9**: Given a status change fails (e.g. task not found or transaction rolls back), then no history entry remains.

## Design

- **Migration** `V3__create_task_status_history.sql` (V1/V2 untouched): table `task_status_history(id BIGINT GENERATED ALWAYS AS IDENTITY PK, task_id UUID NOT NULL REFERENCES task(id) ON DELETE CASCADE, from_status VARCHAR(20) NULL, to_status VARCHAR(20) NOT NULL, changed_at TIMESTAMPTZ NOT NULL)`, index on `(task_id, changed_at, id)`. Backfill with `INSERT ... SELECT` from `task` (AC7). Backfilled `to_status` is the current status, `changed_at` is `created_at`, so earlier changes are unknowable and not invented.
- **domain**: new entity `TaskStatusHistory` (immutable, static factory, no setters). Existing `Task.create` / `Task.changeStatus` stay the single place for rules; `changeStatus` returns the new entry or `Optional.empty()` when unchanged (AC4), so the service persists it. The entity holds `taskId` (UUID), not a JPA association, to keep `Task` simple.
- **persistence**: `TaskStatusHistoryRepository` with `findByTaskIdOrderByChangedAtAscIdAsc(UUID)`. Deletion is by DB `ON DELETE CASCADE` (AC6).
- **application**: `TaskService.create` saves the creation entry; `changeStatus` saves the change entry (same transaction, AC9); new `history(UUID id)` (read-only) throws `TaskNotFoundException` if the task is missing.
- **web**: `GET /api/tasks/{id}/history` in `TaskController` returning `List<StatusHistoryResponse>` record in `TaskDtos` (`TaskStatus fromStatus` nullable, `TaskStatus toStatus`, `Instant changedAt`). Entities don't leave the layer. Add OpenAPI annotations like existing endpoints.
- **UI** (`web/`): `tasksApi.history(id)` using `taskUrl`; a "History" toggle button per task in `TaskList` showing a simple list below the task, loaded lazily on first expand. Creation entry renders as "Created as To do".

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1, AC4 | unit | `TaskServiceTest#changeStatus_recordsHistoryEntry`, `#changeStatus_toSameStatus_recordsNothing` |
| AC2 | unit | `TaskServiceTest#create_recordsCreationEntry` |
| AC3, AC5 | WebMvc | `TaskControllerTest#history_returnsEntriesOldestFirst`, `#history_unknownTask_returns404` |
| AC3, AC6, AC9 | Testcontainers | `TaskStatusHistoryIntegrationTest#ordersOldestFirst`, `#deletingTaskDeletesHistory`, `#failedChange_leavesNoEntry` |
| AC7 | Testcontainers | `StatusHistoryMigrationIntegrationTest#backfillsExistingTasks` (Flyway with `target("2")`, insert a task with plain SQL (not JPA, since the entity mapping already expects V3), then migrate to the latest version) |
| AC8 | Vitest | `TaskList.test.tsx#showsAndHidesHistory`, `#showsMessageWhenHistoryFails`; `api/tasks.test.ts#historyUrl` |
| all | ArchUnit | existing `ArchitectureTest` must stay green |

## Out of scope

- Who made the change (no users yet); history of title/description/due-date changes.
- Pagination of history, history on the list endpoint, editing or purging entries.
- Extending the Playwright journey (can follow up).

## Decisions

- **Backfill** (Gate 1, accepted): one creation entry per existing task, as designed (AC7).
- **Retention** (Gate 1, accepted): none for now.
- **Test naming** (Gate 1): integration tests are named `*IntegrationTest` because the build has no failsafe plugin and Surefire would never run `*IT` classes.

## Risks and open questions

- Unbounded growth: one row per change. Decision (Gate 1): no retention policy for now; revisit with #5-style limits if abused.
- `changedAt` ties: identity `id` is the tiebreaker (AC3) since a fixed test `Clock` gives equal timestamps.
