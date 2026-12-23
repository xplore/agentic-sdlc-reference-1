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
- **AC4**: Given an existing task and two concurrent status changes based on the same version, when both are applied, then exactly one succeeds and the other raises an optimistic-locking failure (the stored task reflects the winner; no 500 path remains).
- **AC5**: Given any other endpoint that writes a `Task` and hits an optimistic-locking failure, then it also returns the same 409 problem detail (handler is global, not per endpoint).
- **AC6**: Given the existing handlers, then 404 (`TaskNotFoundException`) and 400 (`IllegalArgumentException`) behaviour is unchanged.

## Design

- `web` only: add to `ApiExceptionHandler`
  `@ExceptionHandler(ObjectOptimisticLockingFailureException.class) ProblemDetail conflict(...)` returning `ProblemDetail.forStatusAndDetail(HttpStatus.CONFLICT, "The task was modified by someone else. Reload it and try again.")` with a fixed message (not `ex.getMessage()`).
- Should also cover `OptimisticLockingFailureException` (the parent) so non-object variants map the same way; use the parent type in the handler signature.
- Logging: log at DEBUG/INFO without stack trace, so it does not reach Sentry as an error.
- No API shape, DB, migration, domain, service or UI changes. Add the 409 response to the OpenAPI annotations of the status endpoint if annotations exist there.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1, AC2, AC3 | WebMvc | `TaskControllerTest#changeStatusReturns409ProblemDetailOnOptimisticLockFailure` |
| AC4 | Testcontainers integration | `TaskConcurrencyIT#concurrentStatusChangesLetExactlyOneWin` |
| AC5 | WebMvc | `TaskControllerTest#otherWritesReturn409OnOptimisticLockFailure` |
| AC6 | WebMvc | existing 404/400 tests in `TaskControllerTest` stay green |

## Out of scope

- Automatic retry on the server side.
- Exposing version/ETag (`If-Match`) to clients.
- UI handling of 409 (reload prompt).

## Risks and open questions

- Handling the parent `OptimisticLockingFailureException` is slightly broader than the issue states; reviewer to confirm.
- The conflict may surface at transaction commit in the service proxy; the WebMvc test mocks the service, so AC4 covers the real path.
