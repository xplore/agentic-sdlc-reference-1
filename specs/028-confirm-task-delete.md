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
`deleting` flag. The confirmation is an inline panel inside the task's `<li>`, like *Manage tags*.

- **AC1**: Given a task, when I press Delete, then a panel with `role="alertdialog"` and the name
  `Confirm delete "<title>"` appears, the text says `Delete task "<title>"? Its history is deleted
  too. This cannot be undone.`, and `tasksApi.remove` is not called.
- **AC2**: Given the panel is open, when I press `Confirm delete`, then `DELETE /api/tasks/{id}` is
  sent once and, on success, the task leaves the list and the panel is gone.
- **AC3**: Given the panel is open, when I press `Cancel delete` or the Escape key, then the panel
  closes, nothing is sent, the task is unchanged, and focus returns to that task's Delete button.
- **AC4**: Given the panel just opened, then keyboard focus is on `Cancel delete` (the safe
  choice); Tab reaches `Confirm delete`, and Enter/Space on it confirms. The panel is announced by
  screen readers because of `role="alertdialog"` with a name and the description text linked by
  `aria-describedby`.
- **AC5**: Given a confirmation is open on task A, when I press Delete on task B, then A's panel
  closes and B's opens (never two at once).
- **AC6**: Given I pressed `Confirm delete` and the request is in flight, then `Confirm delete` is
  disabled, so a double click sends one request.
- **AC7**: Given the request fails (e.g. 404 or network), when the error arrives, then the existing
  page-level `role="alert"` error shows the message, the task stays, and the panel stays open with
  both buttons enabled, so I can retry or cancel.
- **AC8**: Given the panel is open, when the list reloads (search, filter, sort, tag change, edit
  refetch) and still contains the task, then the panel stays open and shows the current title;
  when the reloaded list no longer contains the task, then the panel is gone and no request is
  sent.
- **AC9**: Given the panel is open on task A, when I press Edit on A, then the panel closes (the
  Delete button is hidden while editing, as today). Starting an edit on another task B does not
  close A's panel.
- **AC10**: Given a task, then the Delete button's name stays `Delete "<title>"` and, while its panel
  is open, has `aria-expanded="true"`; otherwise `aria-expanded="false"`.
- **AC11**: Given a successful delete, then a polite live region (`role="status"`) announces
  `Deleted "<title>".`

## Design

UI only, in `web/`. No API, DB or Java change.

- `TaskList.tsx`: add `confirmingId`, `deleting` state. Delete's `onClick` sets `confirmingId`
  (closing any other). Render the panel under `.actions`, modelled on `TagManager`'s `alertdialog`.
  `onDelete` becomes `(id: string) => Promise<boolean> | void`; the panel closes when it resolves
  `true`/`undefined`, and stays open on `false`. Panel closing for a removed task follows the
  existing "adjust during render" pattern used for `editing`.
- `App.tsx`: `remove` resolves `true` on success and `false` after `setError` (same shape as
  `changeAssignee`). Request is sent with the task id only; no version is involved.
- Focus: refs to the Cancel button (focus on open) and the Delete button (focus on cancel/Escape).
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
| AC3 | Vitest | `TaskList.delete.test.tsx` "cancel and escape close the panel and restore focus" |
| AC4 | Vitest | `TaskList.delete.test.tsx` "focuses cancel; panel has name and description" |
| AC5 | Vitest | `TaskList.delete.test.tsx` "only one confirmation at a time" |
| AC6 | Vitest | `TaskList.delete.test.tsx` "double click confirms once" |
| AC7 | Vitest | `App.test.tsx` "keeps task and panel open when delete fails" |
| AC8 | Vitest | `TaskList.delete.test.tsx` "panel survives reload; closes if task gone" |
| AC9 | Vitest | `TaskList.delete.test.tsx` "edit closes the panel of the same task" |
| AC10 | Vitest | `TaskList.delete.test.tsx` "aria-expanded follows panel" |
| AC11 | Vitest | `App.test.tsx` "announces deletion" |
| AC1, AC2 | Playwright | existing journey: delete step presses Delete then Confirm delete (CI e2e job) |

Existing tests that click Delete and expect immediate removal must be updated to confirm.

## Out of scope

- Undo, recycle bin, soft delete, or any API change.
- Confirmation for other actions (clear due date, status change).
- Changing the tag delete confirmation.
- A modal with focus trap / background inert (the inline panel follows *Manage tags*).

## Risks and open questions

- Inline `alertdialog` isn't modal; it matches *Manage tags* for consistency. A reviewer may prefer
  a true modal `<dialog>`; that would be a separate change touching both screens.
- After a successful delete the focused button disappears, so focus falls to `body`. This spec only
  announces via the live region (AC11); moving focus (e.g. to the next task) is left out. Reviewer
  to decide whether that is acceptable.
- Delete is idempotent-unsafe: if another user deleted the task, the server returns 404 and AC7
  shows it; the user must Cancel and reload.
