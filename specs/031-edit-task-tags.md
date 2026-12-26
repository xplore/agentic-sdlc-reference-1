# Spec 031: Edit a task's tags in the UI

| | |
|---|---|
| Issue | #196 |
| Status | Approved when this file is on `main` (merging its PR is Gate 1) |
| Author | Spec agent |

## Problem

Tags can be set when a task is created, but not changed afterwards in the UI. Users must delete and recreate a task to fix a tag. The API already supports it (`PUT /api/tasks/{id}/tags`, body `{"tags": [...]}`, returns the task) and `TagInput` already implements the entry rules, suggestions and messages. This spec is UI only.

## Acceptance criteria

- **AC1**: Given a task with tags `a`, `b`, when the user chooses "Edit tags", then an inline form shows `TagInput` pre-filled with `a`, `b` (the same component, so the same limits, messages and suggestions as `TaskForm`), plus "Save tags" and "Cancel tags".
- **AC2**: Given that form, when the user removes `a`, adds `c` and saves, then `PUT /api/tasks/{id}/tags` is sent once with `{"tags":["b","c"]}`, the form closes, and the task in the list shows the tags the server returned (including server-assigned colours).
- **AC3**: Given the form, when the user removes every tag and saves, then `{"tags":[]}` is sent and the task shows no tags.
- **AC4**: Given the form, when the user chooses "Cancel tags" (or presses Escape outside an open suggestion list), then no request is sent, the task's tags are unchanged, and the form closes.
- **AC5**: Given the form with no change from the original tags (compared case-insensitively, order ignored), when the user saves, then no request is sent and the form closes.
- **AC6**: Given the save fails (400, 404, 5xx or network), then the form stays open with the user's current tags, the error message is shown inside the form in `role="alert"`, and Save is enabled again so the user can retry or cancel.
- **AC7**: Given a save is in flight, then "Save tags" is disabled, so a double click sends one request, and the tag controls cannot change the list that is being sent.
- **AC8**: Given the form is open, when the list is refetched (create, filter, search, sort, Reload), then the tags the user typed are kept. If the task is not in the refetched list, the form closes with it. The form's starting tags are a snapshot taken when it opened; the save sends the user's current list, never the list's tags.
- **AC9**: Given the form for task A is open, then A's other controls (status, due date, assignee, History, Delete, "Edit") are not shown, and the "Edit tags" and "Edit" buttons of other tasks are disabled; this also holds while the title/description form of any task is open, and the "Edit" buttons are disabled while a tags form is open. Only one inline form exists at a time, so typed text is never lost and the title edit's `version` is never raised by a tag save (spec 026 AC13). After Cancel or save they are enabled again.
- **AC10**: Given a tag filter is active and the user saves tags, then the list is refetched with the current filters, because the task may no longer match. When the task is no longer shown, the status line says `Updated tags of "<title>". It is not shown, because it does not match the filters.` When no tag filter is active, the task is replaced in place and no list request is made.
- **AC11**: Given the save succeeded but the refetch in AC10 fails, then the saved task is already shown (replaced first) and the page-level error is shown; the form is closed.
- **AC12**: Given a task is deleted or the list shows "no tasks" while the form is open, then the form closes without error (as in AC8).
- **AC13**: Given the tags form is open at 390 px and at 1000 px viewport width, then the form (chips, input, buttons, suggestion list) fits inside the window with no horizontal page scroll, and its buttons wrap.

## Design

- **API**: unchanged. `tasksApi.setTags(id, tags: string[])` in `web/src/api/tasks.ts` (`PUT taskUrl(id, 'tags')`, JSON `{tags}`, returns `Task`); extend the `taskUrl` action union with `'tags'`.
- **No version**: `PUT /tags` does not take a `version` and does not conflict; the last save wins. Hence no 409 handling or Reload button here.
- **UI** (`web/src`):
  - `TaskList` gets `onEditTags?: (id, tags: string[]) => Promise<void>` (rejects with the server's error). A separate state `tagEditing: { id, original: string[], tags: string[], error, busy } | null`, independent of the task list and of the `editing` state, so refetches do not reset it (AC8). It is cleared in render when the id leaves the list, like `editing`.
  - **Where**: an "Edit tags" button (`aria-label` `Edit tags of "<title>"`) in the `.actions` row of the task, next to "Edit". Opening the form replaces the tag chips in the task body with `<form className="edit-form tags-form" aria-label='Edit tags of "<title>"'>` containing `<TagInput value onChange />`, an error `<p role="alert" className="error">`, and "Save tags" / "Cancel tags" buttons. Hiding the other controls reuses the condition that hides them during `editing`.
  - **Style**: reuse `.task .edit-form`, `.tag-input` and `.tag-suggestions` from `styles.css`; add only what is needed so `.tag-input` is `max-width: 100%` and buttons wrap (`flex-wrap`). No new colours.
  - **One form at a time** (AC9): "Edit" and "Edit tags" are `disabled` on every task while `editing !== null || tagEditing !== null` (on the task itself the other form's button is hidden along with the other controls).
  - **`App.editTags`**: `const updated = await tasksApi.setTags(id, tags)`; `setError(null)`; replace the task in `tasks`; if `activeTagsRef.current.length > 0`, call `refetchCurrent()`, set the "not shown" status if the task is missing, and on failure `setError(...)` without rejecting (AC11). Errors of `setTags` itself are rethrown to the form, not set at page level (AC6).
  - **Dirty check (AC5)** compares lowercase sorted names.
  - Layers: no Java changes. Architecture rules unaffected.
- **Agent may write**: `web/src/**`.
- **Maintainer implements**: nothing.

## Test plan

Agents can't run the browser tests; AC13 runs in the CI e2e job or by the maintainer (`make e2e`).

| AC | Test type | Where |
|---|---|---|
| AC1 | Vitest | `TaskList.tags.test.tsx#editTagsShowsCurrentTagsInTagInput` |
| AC2 | Vitest | `App.tags.test.tsx#savingSendsFinalTagsOnceAndShowsServerTags`; `api/tasks.test.ts#setTagsSendsPutWithTagsBody` |
| AC3 | Vitest | `App.tags.test.tsx#removingAllTagsSendsEmptyList` |
| AC4 | Vitest | `TaskList.tags.test.tsx#cancelSendsNoRequestAndKeepsTags` |
| AC5 | Vitest | `TaskList.tags.test.tsx#unchangedTagsSendNoRequest` |
| AC6 | Vitest | `App.tags.test.tsx#failedSaveKeepsTagsShowsErrorAndAllowsRetry` |
| AC7 | Vitest | `App.tags.test.tsx#doubleClickOnSaveSendsOneRequest` |
| AC8, AC12 | Vitest | `App.tags.test.tsx#refetchKeepsTypedTags`, `#refetchWithoutTheTaskClosesTagsForm` |
| AC9 | Vitest | `TaskList.tags.test.tsx#hidesOtherControlsAndDisablesOtherEditButtonsWhileOpen`, `#reenablesButtonsAfterCancelAndSave` |
| AC10 | Vitest | `App.tags.test.tsx#saveWithTagFilterRefetchesAndSaysTaskNotShown`, `#saveWithoutTagFilterMakesNoListRequest` |
| AC11 | Vitest | `App.tags.test.tsx#refetchFailureAfterSaveShowsSavedTaskAndError` |
| AC13 | Playwright (CI e2e job / maintainer) | `e2e` `TaskTagsLayoutIT#tagsFormFitsAt390And1000` (checks `scrollWidth <= clientWidth` of the page) |

The existing `TagInput.test.tsx` already covers entry rules, suggestions and messages; they are not duplicated.

## Out of scope

- Bulk tag changes; renaming, colours and deleting tags (stay in *Manage tags*).
- Changing the API or adding a `version` to `PUT /tags`.
- Editing tags and title/description in one form or one request.
- Changing `TagInput` behaviour.

## Risks and open questions

- **Separate form vs. inside the title/description form**: the tags endpoint has no version and is a different request, so one combined Save could half-succeed (and a tag save raises the task's `version`, which would cause a 409 on the title save). A separate form avoids this. Reviewer to confirm.
- **Last write wins**: two users editing tags of the same task overwrite each other. Accepted because the API has no version here.
- **Escape key** in `TagInput` closes only the suggestion list; AC4's Escape-to-cancel is handled by the form when no list is open. Reviewer may drop it if it complicates the component.
