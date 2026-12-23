# Spec 004: Return 409 Conflict on optimistic-locking failures

| | |
|---|---|
| Issue | #3 |
| Status | Draft |
| Author | Spec agent |

## Problem

`Task` uses `@Version` optimistic locking. When two clients change the same task at once (e.g. `PUT /api/tasks/{id}/status`), the loser gets **HTTP 500** because `ObjectOptimisticLockingFailureException` is not handled in `ApiExceptionHandler`. This is a normal client situation, not a server fault: clients need a 409 telling them to reload and retry, and Sentry should not be paged.

## Acceptance criteria

- **AC1**: Given a service call that throws `ObjectOptimisticLockingFailureException`, when the client calls `PUT /api/tasks/{id}/status`, then the response is `409` with content type `application/problem+json`.
- **AC2**: Given the 409 response, then the body has `status` = 409, `title` = "Conflict" and a `detail` telling the client the task was modified concurrently and to reload and retry.
- **AC3**: Given the 409 response, then `detail` does not leak entity class names, ids of internal rows, SQL or stack information from the exception message.
- **AC4**: Given an existing task, when the same task is loaded twice at the same version, both copies are changed and both are saved, then exactly one save succeeds and the other raises an optimistic-locking failure. The failure may surface when the second save is flushed or when its transaction commits. The stored task reflects the winner. The test is deterministic and does not depend on thread timing.
- **AC5**: Given any other endpoint that writes a `Task` and hits an optimistic-locking failure, then it also returns the same 409 problem detail (handler is global, not per endpoint). This covers `PUT /api/tasks/{id}/status`, `PUT /api/tasks/{id}/due-date` and `DELETE /api/tasks/{id}`.
- **AC6**: Given the existing handlers, then 404 (`TaskNotFoundException`) and 400 (`IllegalArgumentException`) behaviour is unchanged.

## Design

- `web` only: add to `ApiExceptionHandler`
  `@ExceptionHandler(ObjectOptimisticLockingFailureException.class) ProblemDetail conflict(...)` returning `ProblemDetail.forStatusAndDetail(HttpStatus.CONFLICT, "The task was modified by someone else. Reload it and try again.")` with a fixed message (not `ex.getMessage()`).
- Handle the parent `OptimisticLockingFailureException` (decided at review) so non-object variants map the same way; use the parent type in the handler signature.
- Logging: log at DEBUG/INFO without stack trace, so it does not reach Sentry as an error.
- No API shape, DB, migration, domain, service or UI changes. Add the 409 response to the OpenAPI annotations of each write endpoint (`PUT /{id}/status`, `PUT /{id}/due-date`, `DELETE /{id}`) that has annotations. `TaskController` has none today, so do not add annotations just for this.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1, AC2, AC3 | WebMvc | `TaskControllerTest#changeStatusReturns409ProblemDetailOnOptimisticLockFailure` |
| AC4 | Testcontainers integration | `TaskConcurrencyIntegrationTest#staleSecondSaveRaisesOptimisticLockingFailure` (named `*Test` so Surefire runs it; the build has no failsafe plugin) |
| AC5 | WebMvc | `TaskControllerTest#otherWritesReturn409OnOptimisticLockFailure` (status, due-date, delete) |
| AC6 | WebMvc | existing 404/400 tests in `TaskControllerTest` stay green |

## Out of scope

- Automatic retry on the server side.
- Exposing version/ETag (`If-Match`) to clients.
- UI handling of 409 (reload prompt).

## Risks and open questions

- None open. Handling the parent `OptimisticLockingFailureException` was approved at review.
- The conflict may surface at transaction commit in the service proxy; the WebMvc test mocks the service, so AC4 covers the real path.
