# Spec 099: Example

## Problem

Something is missing.

## Acceptance criteria

- **AC1**: Given a task, when it is saved, then it is stored.
- **AC2**: Given a bad task, when it is saved, then a 400 is returned.
- **AC3**: Given a quoted `TBD` marker, when scanned, then it is ignored.

## Design

Small.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1 | Unit | `TaskServiceTest` |
| AC2 to AC3 | Web | `TaskControllerTest`, `web/src/App.test.tsx`, `tools/gates/test-x.sh`, `e2e/src/test/java/JourneyTest.java` |
| AC3 | Manual | PR checklist |

## Out of scope

Nothing.

## Risks and open questions

None.
