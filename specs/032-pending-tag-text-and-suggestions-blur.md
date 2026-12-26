# Spec 032: Typed but not added tag text on create, and suggestions close on blur

| | |
|---|---|
| Issue | #212 |
| Status | Approved when this file is on `main` (merging its PR is Gate 1) |
| Author | Spec agent |

## Problem

In the "New task" form a tag counts only after Enter or a comma. A user who types `urgent` and clicks "Add task" gets a task without the tag, and nothing says so. Spec 031 solved this for the edit-tags form: the save is blocked and an alert tells the user what to do. This spec uses the same solution for "New task". It also fixes a second defect in `TagInput` (both forms): the suggestion list stays open when focus leaves the field, and can cover the message or button below it. UI only.

## Decision

**Block, do not auto-add.** Auto-adding would bypass the tag rules (length, number, control characters) at a point where the user can't see the message, and it would behave differently from the edit form. Blocking reuses `TagInput`'s `onTextChange` and the exact message of spec 031.

## Acceptance criteria

- **AC1**: Given the "New task" form with a title and text in the tags field that is not added (not only spaces), when the user chooses "Add task" (or presses Enter in the title field), then no request is sent, the form keeps all its values, and a `role="alert"` inside the form says exactly `Press Enter to add "<text>", or clear it, before you add the task.` (`<text>` is the text trimmed.)
- **AC2**: Given the alert from AC1, when the text is added (Enter or comma) or cleared, then the alert goes away; after that "Add task" sends the task with the added tag. Typing more text while the alert is shown keeps the alert, with the new text in it, until the text is added or cleared.
- **AC3**: Given the alert from AC1, then keyboard focus goes to the tag input, so that Enter adds the text.
- **AC4**: Given text of only spaces in the tags field, when the user chooses "Add task", then it counts as empty: the task is created without that text and no alert is shown.
- **AC5**: Given text that breaks a tag rule (for example 31 characters), when the user chooses "Add task", then no request is sent and the AC1 alert is shown. When the user then presses Enter, `TagInput` shows its own rule message (`Tag name must be at most 30 characters.`), unchanged.
- **AC6**: Given a create that fails or returns `false` (spec 027), when the form stays open, then the tags already added are kept, as today. A blocked submit (AC1) is not a failed create: no error is shown at page level and the "Add task" button is enabled.
- **AC7**: Given a create is in flight (`busy`), when the user clicks "Add task" again, then still one request is sent (unchanged). The pending-text check runs before the request and does not change `busy`.
- **AC8**: Given the list of tasks reloads (filter, search, sort, Reload, a create) while the alert or the typed text is shown, then the text and the alert stay: the form's state is independent of the list. After a successful create the tags field is empty, because a create can only succeed when there was no pending text.
- **AC9**: Given the list of suggestions is open, when focus leaves the tags field (Tab, or a click anywhere else), then the list closes and the typed text stays. This applies to "New task" and to the edit-tags form, since both use `TagInput`.
- **AC10**: Given the list of suggestions is open, when the user presses the mouse on a suggestion, then the tag is added (as today). The field does not lose focus before the choice is made (`mousedown` default is prevented).
- **AC11**: Given the field has lost focus (AC9) and a suggestions response for the old text arrives afterwards, then the list stays closed. When the user focuses the field and changes the text, suggestions work again.
- **AC12**: Given the alert of AC1 is shown at 390 px and at 1000 px viewport width, then the alert and the "Add task" button are inside the window with no horizontal page scroll, and the alert is not covered by a suggestion list (the list is closed when focus is on the button).
- **AC13**: Given the "New task" form, then `TaskForm` passes `onTextChange` to `TagInput`; the edit-tags form behaves as in spec 031 (no change to its messages).

## Design

- **API / Java**: no change.
- **`TagInput.tsx`**: add `onBlur` on the input that calls `setOpen(false)` and `setActive(-1)`. Keep a `focused` ref (set in `onFocus`/`onBlur`); the suggestions response handler calls `setOpen(fresh.length > 0 && focused.current)` (AC11). Text, chips and error are untouched on blur. Suggestion `onMouseDown` already calls `preventDefault`, so a click doesn't blur the input (AC10).
- **`TaskForm.tsx`**: state `pendingText` (from `onTextChange`) and `showPending`. In `submit`: if `pendingText.trim()` is non-empty, set `showPending`, focus the tag input (ref passed to `TagInput`) and return before `setBusy`. `showPending` is cleared when the trimmed text becomes empty. Render the alert directly after `TagInput`, before the button: `<p role="alert" className="error">`, reusing the existing `.error` style (no new colours; it is a full-width item of the form's wrapping flex layout, `flex-basis: 100%`, with `overflow-wrap: anywhere` so a long text does not widen the page).
- **Message**: the wording differs from spec 031 only in the last words (`add the task` instead of `save`), because the button is "Add task". Spec 031's message is unchanged.
- **Layers**: no Java changes; architecture rules unaffected.
- **Agent may write**: `web/src/**`, `e2e/src/test/java/**` (the Playwright test).
- **Maintainer implements**: nothing.

## Test plan

Agents can't run the browser tests; AC12 runs in the CI e2e job or by the maintainer (`make e2e`).

| AC | Test type | Where |
|---|---|---|
| AC1 | Vitest | `TaskForm.test.tsx#pendingTagTextBlocksCreateAndShowsExactAlert`, `#enterInTitleAlsoBlocks` |
| AC2 | Vitest | `TaskForm.test.tsx#alertGoesAwayWhenTextIsAddedOrCleared`, `#alertKeepsNewTextWhileTyping`, `#addedTagIsSentAfterAlert` |
| AC3 | Vitest | `TaskForm.test.tsx#blockedSubmitFocusesTagInput` |
| AC4 | Vitest | `TaskForm.test.tsx#spacesOnlyTextCountsAsEmpty` |
| AC5 | Vitest | `TaskForm.test.tsx#textBreakingTagRuleIsBlockedAndEnterShowsRuleMessage` |
| AC6 | Vitest | `TaskForm.test.tsx#blockedSubmitIsNotAFailedCreate`; existing 027 tests stay green |
| AC7 | Vitest | `TaskForm.test.tsx#doubleClickStillSendsOneRequest` |
| AC8 | Vitest | `App.test.tsx#reloadKeepsPendingTagTextAndAlert` |
| AC9 | Vitest | `TagInput.test.tsx#blurClosesSuggestionsAndKeepsText`; `TaskList.tags.test.tsx#blurClosesSuggestionsInEditTagsForm` |
| AC10 | Vitest | `TagInput.test.tsx#mouseDownOnSuggestionStillAddsTag` |
| AC11 | Vitest | `TagInput.test.tsx#lateSuggestionsAfterBlurStayClosed`, `#suggestionsWorkAgainAfterRefocus` |
| AC12 | Playwright (CI e2e job / maintainer) | `ResponsiveLayoutE2eIT#pendingTagAlertFitsAt390And1000` (existing class and helpers; checks `scrollWidth <= clientWidth`, the alert and button inside the viewport, list hidden after Tab) |
| AC13 | Vitest | `TaskList.tags.test.tsx` (existing spec 031 tests stay green, unchanged messages) |

Every row of this table needs its test in the implementation PR; none may be left out.

## Out of scope

- Auto-adding the typed text as a tag.
- Closing the list on other events (Escape already closes it).
- Reopening the list on focus without a text change.
- Changes to the tag rules, the API, or the message of spec 031.
- Other fields that hold typed text (title, assignee).

## Risks and open questions

- **Block vs. auto-add**: blocking costs the user one more keypress but keeps one behaviour in both forms and shows the rule messages. Reviewer to confirm.
- **Two similar messages**: `before you save` (edit form) and `before you add the task` (create form). Reviewer may prefer a single shared wording; that would change spec 031's message and its tests.
- **Blur and screen readers**: closing the list on blur also removes `aria-expanded`; this is the expected combobox behaviour.
