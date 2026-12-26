# Spec 029: The page fits the window on phones and small screens

| | |
|---|---|
| Issue | #203 |
| Status | Approved when this file is on `main` (merging its PR is Gate 1) |
| Author | Spec agent |

## Problem

At 390 px (a phone) and at 1000 px wide, the page is wider than the window. The new-task form and
the buttons of each task run past the right edge, so **Delete** and **Edit** can only be reached by
scrolling sideways. Cause: `.task-form` and `.task .actions` in `web/src/styles.css` are flex rows
that don't wrap, and each task row has several inputs (assignee, date) with their own minimum
widths. Vitest can't lay out a page, so the check must run in a real browser.

## Acceptance criteria

State of the UI today (checked against `main`): the delete confirmation (#194, spec 028) and the
edit form (#181) both exist; both are in scope. Editing tags (#196) does not exist yet and is not
covered. Nothing here changes state or data: it is CSS only, so every action that changes what is
shown (create, edit, delete, filter, history, manage tags) must keep the page within the window.
Layout tests set the viewport, then check `scrollWidth`.

**How the tests find each control** (Playwright `getByRole`, role and full accessible name; `<title>`
is the task's unique title):

| Control | Locator |
|---|---|
| Status | button `Move "<title>" to <status>` |
| History | button `History` (as named in the UI) |
| Delete | button `Delete "<title>"` |
| Edit | button `Edit "<title>"` |
| Clear (due date) | button `Clear due date for "<title>"` |
| Delete confirmation | buttons named exactly `Cancel delete` and `Confirm delete` |
| Edit form | buttons `Save` and `Cancel` |
| New-task form | button `Add task` |

The implementer checks each name against the components before writing the test; if a name differs
from the table, the implementer uses the real name and says so in the PR.

- **AC1**: Given a window 390 px wide and a task with a due date, an assignee and a long title, when
  the page has loaded, then `document.documentElement.scrollWidth <= window.innerWidth`.
- **AC2**: Given the same task in a window 1000 px wide, then the same holds.
- **AC3**: Given 390 px, when I open the delete confirmation on the task, then `scrollWidth` still
  fits, and `Cancel delete` and `Confirm delete` are inside the viewport (bounding box right edge
  <= window width).
- **AC4**: Given 390 px, when I expand History on a task that has entries, then `scrollWidth` still
  fits.
- **AC5**: Given 390 px, when I press Edit, then the edit form is open, `scrollWidth` fits, and
  `Save` and `Cancel` are inside the viewport.
- **AC6**: Given 390 px, then every button of the task (status `Move "<title>" to <status>`,
  `History`, `Delete`, `Edit`, `Clear due date for "<title>"`) and of the new-task form (`Add task`)
  has its right edge inside the viewport, with no sideways scroll needed to click it.
- **AC7**: Given 390 px and 1000 px, when a task has several tags and the tag filter has several
  active tags, then `scrollWidth` fits (chips wrap).
- **AC8**: Given, at 390 px, a title or description of 200 unbroken characters (no spaces) or an
  assignee of 40 unbroken characters, then `scrollWidth` fits (text breaks rather than widening the
  page). This also holds outside the task: after a delete, the status message
  (`Deleted "<title>".`) and the error (`Could not delete "<title>". Reason: …`) show the long title
  above the list, and `scrollWidth` still fits.
- **AC9** (guard; passes before and after the change): Given a window 1280 px wide, then `main` is
  still at most 720 px wide (desktop layout unchanged) and the page does not scroll sideways.
- **AC10**: Given 390 px and a tag of 30 unbroken characters, when I open *Manage tags*, then
  `scrollWidth` fits, and it still fits with the tag's rename form, its colours and its delete
  confirmation open; every button in these states has its right edge inside the viewport.

## Design

CSS only in `web/src/styles.css`; no change to components, API, or data.

- `.task-form`: `flex-wrap: wrap`; inputs get `min-width: 0` and a sensible `flex: 1 1 10rem` so
  they wrap onto several lines on narrow windows. The submit button may take its own line.
- `.task .actions`: `flex-wrap: wrap`; inputs inside get `min-width: 0` and `max-width: 100%`.
- `.task`: children may shrink (`min-width: 0`); text (`strong`, `p`) gets
  `overflow-wrap: anywhere`.
- `.edit-form`: a column flex/grid with `input` and `textarea` at `width: 100%` and
  `box-sizing: border-box`; its buttons wrap.
- `.history` and `.delete-confirm`: `overflow-wrap: anywhere`.
- `[role="status"]` and `.error` (messages that show a task title above the list):
  `overflow-wrap: anywhere`.
- *Manage tags* (rename form, colours, delete confirmation): same approach, wrap and
  `overflow-wrap: anywhere` for the tag name, `min-width: 0` on its inputs, wrapping buttons. The
  implementer finds its selectors in the components.
- Add `box-sizing: border-box` to inputs so padding doesn't widen them. Add `min-width: 0` to
  `.tag-input` and `.tag-input input`: replace the fixed `min-width: 8rem` with `min-width: 0` plus
  `flex: 1 1 8rem`.
- Do not hide overflow on `html`/`body` (`overflow-x: hidden`): that hides the bug and cuts off
  buttons. The test checks button positions as well (AC3, AC5, AC6).
- Keep `main` at `max-width: 720px`.

- **Agent may write**: `web/src/styles.css`,
  `e2e/src/test/java/dev/agenticsdlc/taskflow/e2e/ResponsiveLayoutE2eIT.java` (new; or additions to
  `TaskFlowE2eIT`).
- **Maintainer implements**: nothing.

## Test plan

Agents have no Docker; the Playwright tests run in the CI e2e job (`make e2e` locally by a
maintainer). They create their tasks through the API (`page.request()`) and use unique titles.
A shared helper `assertFits(page)` compares `document.documentElement.scrollWidth` with
`window.innerWidth`, and checks bounding boxes where stated. Use `browser.newPage(new
Browser.NewPageOptions().setViewportSize(w, h))`.

Tests that differ only in the width or in the state that is open are one `@ParameterizedTest`.
Create as few tasks as possible (for example one task with a due date, assignee, long title and
tags, shared by the tests that only read it): the API allows 30 new tasks a minute per client, and
the other browser tests share that limit. The error case of AC8 is produced by failing the delete
request in the browser (`page.route`), not by creating another task.

| AC | Test type | Where |
|---|---|---|
| AC1, AC2 | Playwright | `ResponsiveLayoutE2eIT#pageFitsAtWidth` (parameterized: 390, 1000) |
| AC3, AC4, AC5 | Playwright | `ResponsiveLayoutE2eIT#openStateFitsAt390Px` (parameterized: delete confirmation, history, edit form) |
| AC6 | Playwright | `ResponsiveLayoutE2eIT#allButtonsReachableAt390Px` |
| AC7 | Playwright | `ResponsiveLayoutE2eIT#tagsWrapAtWidth` (parameterized: 390, 1000) |
| AC8 | Playwright | `ResponsiveLayoutE2eIT#longUnbrokenTextDoesNotWidenPage` (parameterized: long title, long description, long assignee, status message, error message) |
| AC9 | Playwright | `ResponsiveLayoutE2eIT#desktopLayoutUnchangedAt1280Px` |
| AC10 | Playwright | `ResponsiveLayoutE2eIT#manageTagsFitsAt390Px` (parameterized: list, rename form, colours, delete confirmation) |

Agents cannot run the browser tests, so the implementer says in the PR that CI is the first run.
Every test except AC9 (a guard that passes before and after) must fail on `main` before the CSS
change; the maintainer checks this before merging.

## Out of scope

- A redesign, a mobile navigation, new breakpoints beyond what wrapping needs.
- Touch target sizes, dark mode, and other accessibility work.
- Visual regression (screenshot) tests.

## Decisions

- Wrapping with `flex-wrap` is chosen over media queries because it fixes 1000 px and 390 px with
  one rule. The maintainer accepted this at Gate 1.

## Risks and open questions

- The native date input has a browser-dependent minimum width in Chromium; the e2e job runs
  Chromium only, so other browsers are not covered.
- Task-level layout (title block, then actions on their own line) may look different from today at
  mid widths; that is accepted.
- The e2e tests depend on seeded tasks via the API; they must clean up the tasks they create.
