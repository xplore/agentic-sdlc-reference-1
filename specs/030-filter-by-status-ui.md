# Spec 030: Filter the task list by status in the UI

| | |
|---|---|
| Issue | #195 |
| Status | Approved when this file is on `main` (merging its PR is Gate 1) |
| Author | Spec agent |

## Problem

`GET /api/tasks?status=` already filters by status, but the UI can't use it. Users who want to see only what is still to do must scroll past finished tasks. This adds a "Status" select above the list. It is UI only; the API does not change.

## Acceptance criteria

Status values are `TODO`, `IN_PROGRESS`, `DONE`. "All" means no status filter.

- **AC1**: Given the page, then a labelled select "Status" offers "All statuses" (selected initially), "To do", "In progress" and "Done". The first load sends no `status` parameter.
- **AC2**: Given the user picks "To do", "In progress" or "Done", then one request is made with `status=TODO`, `IN_PROGRESS` or `DONE`, and the list shows exactly that response.
- **AC3**: Given a status is chosen, when the user searches, changes tags, the assignee or the sort, then the request includes the status as well as the other filters. Given a status is chosen, when the user changes the status, then the request includes the current `q`, `tag`, `assignee` and `sort`.
- **AC4**: Given a status is chosen, when the user picks "All statuses", then the list is reloaded without `status` and equals the unfiltered list for the same other filters.
- **AC5**: Given a status is chosen and no task matches, then the list shows "No tasks have this status." and the select stays usable. Other filters' empty messages keep their precedence (assignee, tags, search); the status message shows only when none of those apply.
- **AC6**: Given a status is chosen, when the user creates a task, then the list is refetched with the current filters (including status) instead of prepending, so the new task appears only if it matches. A new task is "To do", so under "Done" it does not appear. When the refetched list does not contain the new task (for any filter, because the condition is the same), the status region (`role="status"`, spec 028) says exactly `Created "<title>". It is not shown, because it does not match the filters.` If the refetch fails, the message from spec 027 (AC6 there) is shown instead.
- **AC7**: Given a status is chosen, when the user moves a task to another status with its status button and the request succeeds, then no list request is made: the task is replaced in place with the response, and dropped from the list if it no longer matches the chosen status. When a task is dropped this way, the status region says exactly `Moved "<title>" to <status label>.` (label as in the select, e.g. "Done"), and if the keyboard focus was on that task, it moves to that message, as after a delete. Nothing is announced when the task stays in the list. When the request fails, the list stays and the existing error is shown, as today. With "All statuses" the task is replaced in place, as today.
- **AC8**: Given a status is chosen, when the user edits a task, changes its assignee or due date, or deletes it, then behaviour is unchanged by this spec (edit/assignee/due date replace in place or refetch under the existing rules; delete removes it). A status filter alone never causes an extra refetch for these.
- **AC9**: Given two list requests overlap (status change while a search, sort or earlier status request is in flight), then only the response of the newest request is applied; the older one is ignored, including when it fails.
- **AC10**: The app remembers the status of the last list that was applied. While a list request is in flight, the select shows the new choice. Once no request is running, the select always shows the remembered status. Given the **newest** list request fails, whatever started it (status, search, tags, assignee or sort), then the existing error alert shows the message, the previous list stays, and the select and the filter go back to the remembered status, so the user can pick the same value again to retry. A failure of an older request changes nothing. Picking another value, or "All statuses", also works. A later success clears the alert.
- **AC11**: Given the select with a status chosen, when the Manage tags screen is opened and closed, then the chosen status is still selected and used by the refetch on return.
- **AC12**: Given `searchUrl`, then `status` is added only for the three valid values, never for "All". Any other value throws and no request is made.
- **AC13**: Given the select is placed with the other list controls (after "Sort by"), then the page does not scroll horizontally at 390 px and 1000 px wide, and the select is fully visible and reachable by keyboard.
- **AC14**: Given an announcement from AC6 or AC7 is shown, when a new announcement is made, then it replaces the previous one; and when the user starts any create, delete or status change, then the announcement is cleared.

## Design

- **No API, DB or backend change.** `TaskController` already accepts `status` (`Optional<TaskStatus>`).
- **api (`web/src/api/tasks.ts`)**: `searchUrl(q, tags, assignee, sort, status?: TaskStatus)` appends `status=<value>` only if it is one of the three known values (checked against a constant list); otherwise throws. `tasksApi.list` takes `status?: TaskStatus`.
- **UI**: new `StatusFilter` component (a labelled `<select>`, like `SortSelect`, same styling and class pattern, e.g. `status-filter`; no new CSS beyond what `.sort-select` has, shared if needed). Option values `ALL`, `TODO`, `IN_PROGRESS`, `DONE`. Placed directly after `SortSelect` and before `TagFilterBar`. Labels for the options reuse the `LABEL` map's wording.
- **`App.tsx`**: keep `status filter` in a ref plus state (name it `statusFilter`; `status` is already the delete announcement), like sort. Pass it in every `tasksApi.list` call: the debounced search, `reload`, `refetchCurrent`. Changing it calls `reload()` (existing request-sequence guard). `create` refetches instead of prepending when the filter is set (extend the existing condition); if the refetched list lacks the new task, it sets the AC6 announcement, and if the refetch fails it shows the spec 027 message. `changeStatus` does not refetch: on success it replaces the task in place and removes it when its new status differs from the chosen one, then sets the AC7 announcement and moves focus to the status region if the task had focus (same mechanism as delete). A `lastAppliedStatus` ref holds the status of the last applied list; the select shows the new choice while a request is in flight. When the newest list request fails, whatever started it, the ref and state for the filter are reset to `lastAppliedStatus`; `reload` therefore needs to report failure to the caller or take the previous value. Stale failures are ignored (AC9). The announcement is a single piece of state, replaced by each new one and cleared when a create, delete or status change starts (AC14), reusing the existing status region from spec 028.
- **`TaskList`**: new prop `statusFiltered`; message "No tasks have this status." after the search message and before "No tasks yet." Existing tests of the other messages are not changed.
- **Where it goes / style**: in the control row with search, assignee and sort; wraps with them on narrow windows; native select, no custom styling.
- **Agent may write**: `web/src/**` and its tests, `e2e/src/test/**` (the responsive test), `docs/` UI notes.
- **Maintainer implements**: nothing.

## Test plan

Agents can't run Docker or Playwright; the Playwright test (AC13) runs in CI (`./mvnw verify` e2e job) or by the maintainer with `make up && make e2e`.

| AC | Test type | Where |
|---|---|---|
| AC1 | Vitest | `StatusFilter.test.tsx` "offers all, to do, in progress and done"; `App.test.tsx` "first load sends no status" |
| AC2 | Vitest | `App.test.tsx` one `it.each` over `TODO`, `IN_PROGRESS`, `DONE`: "choosing a status requests it and shows the response" |
| AC3 | Vitest | `App.test.tsx` one `it.each` over search, tags, assignee and sort: "keeps status on <filter> change"; "status change keeps other filters" |
| AC4 | Vitest | `App.test.tsx` "choosing all statuses drops the status" |
| AC5 | Vitest | `TaskList.test.tsx` "shows status empty message", "other empty messages win"; `App.test.tsx` "status with no match" |
| AC6 | Vitest | `App.test.tsx` "create refetches under a status filter", "created task hidden by a filter is announced" (under "Done"; also one other filter), "refetch failure after create shows the spec 027 message" |
| AC7 | Vitest | `App.test.tsx` "moving a task out of the filtered status removes it in place without a list request and announces it", "focus moves to the message when the focused task leaves", "nothing is announced when the task stays", "failed status change keeps the list and shows the error", "no extra request with all statuses" |
| AC8 | Vitest | `App.test.tsx` one `it.each` over edit, assignee, due date and delete: "<action> does not refetch only because of status" |
| AC9 | Vitest | `App.test.tsx` "ignores a slower older response after a status change", "ignores a stale failure" |
| AC10 | Vitest | `App.test.tsx` "status request failure shows alert, keeps list and reverts select", "can retry the same status", "select shows the new choice while the request is in flight", "failure of a search, tag, assignee or sort request reverts the status to the remembered one", "pick To do then Done before the first answer; the first fails: select stays on Done, nothing reverts" |
| AC11 | Vitest | `App.test.tsx` "status survives manage tags" |
| AC12 | Vitest | `tasks.test.ts` "searchUrl adds status only for valid values", "rejects unknown status" |
| AC13 | Playwright | `ResponsiveLayoutE2eIT#pageFitsAtWidth` (extended; 390 and 1000) checks the select is visible, in the viewport width, and `scrollWidth` fits |
| AC14 | Vitest | `App.test.tsx` "a new announcement replaces the previous one", `it.each` over create, delete and status change: "starting <action> clears the announcement" |

## Out of scope

- Several statuses at once, remembering the choice between visits, URL persistence.
- Any API, database or backend change; status counts on options.
- Changing the existing status button behaviour with "All statuses".

## Decisions

Confirmed by the maintainer at Gate 1:

- **A task leaves the list after a status change (AC7)**: confirmed. It is replaced in place and dropped if it no longer matches, with no refetch, so there is no refetch failure to handle. It is announced as `Moved "<title>" to <status label>.`, and focus moves to that message if the task had it.
- **A new task hidden by the filters (AC6)**: announced as `Created "<title>". It is not shown, because it does not match the filters.` for every filter.
- **Revert on failure (AC10)**: the select shows the status of the list on screen once no request is running. The newest failed request reverts it, whatever started it; older failures change nothing. This differs from the sort select, which keeps the new choice after a failure.
- **Announcements (AC14)**: a new one replaces the previous one; starting a create, delete or status change clears it.
- **Empty message precedence (AC5)**: confirmed. The status message is shown last, so it is not named when another filter is also on.

## Risks and open questions

- None open.
