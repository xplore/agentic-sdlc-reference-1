# Spec 028: Ask before deleting a task

| | |
|---|---|
| Issue | #194 |
| Status | Approved when this file is on `main` (merging its PR is Gate 1) |
| Author | Spec agent |

## Problem

**Delete** on a task removes it and its history at once, and this can't be undone. The button sits
next to **History** and **Edit**, so a wrong click is easy. Deleting a tag in *Manage tags* already
asks first. Deleting a task should need a second, deliberate step in the same way.

## Acceptance criteria

State: `TaskList` holds `confirmingId: string | null` (one confirmation open at a time) and a
`deleting` flag. `deleting` applies to the whole list: one delete at a time. The confirmation is an inline panel inside the task's `<li>`, like *Manage tags*.

- **AC1**: Given a task, when I press Delete, then a panel with `role="alertdialog"` and the name
  `Confirm delete "<title>"` appears, the text says `Delete task "<title>"? Its history is deleted
  too. This cannot be undone.`, and `tasksApi.remove` is not called.
- **AC2**: Given the panel is open, when I press `Confirm delete`, then `DELETE /api/tasks/{id}` is
  sent once and, on success, the task leaves the list and the panel is gone.
- **AC3**: Given the panel is open, when I press `Cancel delete` or the Escape key, then the panel
  closes, nothing is sent, the task is unchanged, and focus returns to that task's Delete button.
  The Escape handler is on the panel, so it works while focus is inside the panel; Escape
  elsewhere on the page does nothing.
- **AC4**: Given the panel just opened, then keyboard focus is on `Cancel delete` (the safe
  choice); Tab reaches `Confirm delete`, and Enter/Space on it confirms. The panel is announced by
  screen readers because of `role="alertdialog"` with a name and the description text linked by
  `aria-describedby`.
- **AC5**: Given a confirmation is open on task A, when I press Delete on task B, then A's panel
  closes and B's opens (never two at once).
- **AC6**: Given I pressed `Confirm delete` and the request is in flight, then `Confirm delete`,
  `Cancel delete`, the Escape key, Edit on this task and Delete on every task do nothing: the panel
  can't close or move until the answer arrives, and a double click sends one request. These
  controls use `aria-disabled="true"` and ignore the action (not `disabled`), so keyboard focus
  isn't lost.
- **AC7**: Given the request fails with anything other than 404 (e.g. 500 or network), when the
  error arrives, then the page-level `role="alert"` error reads exactly
  `Could not delete "<title>". Reason: <error message>`, the task stays, and the panel stays open
  with all its controls working again and focus where it was. If I press Cancel afterwards, the
  message stays until my next action; it names the task and is still true. Starting a delete with
  `Confirm delete` clears the page error, like every other action that uses `run` today, so a
  successful retry leaves no error on the page. Opening or cancelling the panel does not clear it.
- **AC8**: Given the panel is open, when the list reloads (search, filter, sort, tag change, edit
  refetch) and still contains the task, then the panel stays open and shows the current title;
  when the reloaded list no longer contains the task, then the panel is gone and no request is
  sent. (For a reload while the delete is in flight, see AC13.)
- **AC9**: Given the panel is open on task A, when I press Edit on A, then the panel closes (the
  Delete button is hidden while editing, as today). Starting an edit on another task B does not
  close A's panel.
- **AC10**: Given a task, then the Delete button's name stays `Delete "<title>"` and, while its panel
  is open, has `aria-expanded="true"`; otherwise `aria-expanded="false"`.
- **AC11**: Given a successful delete, then a polite live region (`role="status"`) announces
  `Deleted "<title>".` The region is always in the page, also when the list is empty, and its text
  is cleared when a new delete starts.
- **AC12**: Given the request answers 404 (the task is already gone), then it counts as success:
  the task leaves the list as in AC2, `Deleted "<title>".` is announced as in AC11, and no error
  is shown.
- **AC13**: Given the delete is in flight and the list reloads without the task, then the panel
  goes away. When the answer arrives, success is announced as in AC11 and a failure shows the
  message from AC7.
- **AC14**: Given a successful delete and keyboard focus still in the panel, then focus moves to
  the status message (`tabIndex={-1}`), not to another button. If focus is elsewhere, it is not
  moved.

## Design

UI only, in `web/`. No API, DB or Java change.

- `TaskList.tsx`: add `confirmingId`, `deleting` state. Delete's `onClick` sets `confirmingId`
  (closing any other) and is ignored while `deleting`; so are Confirm, Cancel, Escape and Edit
  (`aria-disabled="true"` plus an early return, never `disabled`). Render the panel under `.actions`, modelled on `TagManager`'s `alertdialog`.
  `onDelete` becomes `(id: string) => Promise<boolean> | void`; the panel closes when it resolves
  `true`/`undefined`, and stays open on `false`. The panel is tied to the task id, so it goes away
  when a reload removes the task even while `deleting`; the result is still reported (AC13). Panel closing for a removed task follows the
  existing "adjust during render" pattern used for `editing`.
- `App.tsx`: `remove` resolves `true` on success or 404 and `false` after `setError` with
  `Could not delete "<title>". Reason: <error message>` (same shape as `changeAssignee`). The
  title is captured when the delete starts, so AC13 can still name it. It clears the status text
  when a delete starts and sets `Deleted "<title>".` on success. The status region is rendered
  unconditionally, outside the list. Request is sent with the task id only; no version is involved.
- Focus: refs to the Cancel button (focus on open) and the Delete button (focus on cancel/Escape).
  After success, if `document.activeElement` is inside the panel, focus the status element
  (`tabIndex={-1}`); otherwise leave focus alone.
- Reuse existing `.danger` styling; add minimal CSS only if the panel needs spacing.

- **Agent may write**: `web/src/components/TaskList.tsx`, `web/src/App.tsx`, `web/src/**/*.test.tsx`,
  `web/src/*.css`, `e2e/` journey step if one deletes a task.
- **Maintainer implements**: nothing.

## Test plan

Agents can run Vitest; the Playwright journey runs in the CI e2e job.

| AC | Test type | Where |
|---|---|---|
| AC1 | Vitest | `TaskList.delete.test.tsx` "asks before deleting and sends nothing" |
| AC2 | Vitest | `TaskList.delete.test.tsx` "deletes once confirmed" ; `App.test.tsx` "removes task after confirm" |
| AC3 | Vitest | `TaskList.delete.test.tsx` "cancel and escape close the panel and restore focus"; "escape outside the panel does nothing" |
| AC4 | Vitest | `TaskList.delete.test.tsx` "focuses cancel; panel has name and description" |
| AC5 | Vitest | `TaskList.delete.test.tsx` "only one confirmation at a time" |
| AC6 | Vitest | `TaskList.delete.test.tsx` "double click confirms once"; table "controls do nothing while deleting" (Confirm, Cancel, Escape, Edit on this task, Delete on this and another task: no call, panel unchanged, `aria-disabled="true"`, focus kept) |
| AC7 | Vitest | `App.test.tsx` table "failed delete keeps task and panel; exact message" (500, network error); "cancel after failure keeps the message"; "successful retry clears the error" |
| AC12 | Vitest | `App.test.tsx` "404 counts as deleted" (task gone, announced, no alert) |
| AC8 | Vitest | `TaskList.delete.test.tsx` "panel survives reload; closes if task gone": asserts the current title and that no request is sent |
| AC9 | Vitest | `TaskList.delete.test.tsx` "edit closes the panel of the same task"; "edit on another task leaves the panel open" |
| AC10 | Vitest | `TaskList.delete.test.tsx` "aria-expanded follows panel" |
| AC11 | Vitest | `App.test.tsx` "announces deletion": the status region exists before the delete (also with an empty list), holds the text after, and is cleared when a new delete starts |
| AC13 | Vitest | `App.test.tsx` table "reload without the task during delete" (success announced, failure shows AC7 message) |
| AC14 | Vitest | `App.test.tsx` table "focus after delete" (in panel: status focused; elsewhere: unchanged) |
| AC1, AC2 | Playwright | existing journey: delete step presses Delete then Confirm delete (CI e2e job) |

Tests that differ only in their data (AC6 controls, AC7 failure kinds, AC13 outcomes, AC14 focus
positions) are written as one table (`it.each`), not as copies.

Existing tests that click Delete and expect immediate removal must be updated to confirm.

## Out of scope

- Undo, recycle bin, soft delete, or any API change.
- Confirmation for other actions (clear due date, status change).
- Changing the tag delete confirmation.
- A modal with focus trap / background inert (the inline panel follows *Manage tags*).

## Decisions

- **Inline panel, not a modal** (accepted by the maintainer): it follows *Manage tags*. A true
  modal `<dialog>` would be a separate change touching both screens.
- **404 counts as success**: the task is already gone, which is what the user wanted (AC12).
- **One delete at a time** across the whole list (AC6).
- **Focus after success** goes to the status message when it was in the panel (AC14); this replaces
  the earlier open question about focus falling to `body`.

## Risks and open questions

- Controls ignored with `aria-disabled` look inert but stay focusable; this is intended, so focus
  isn't lost while the request is pending.
