# Spec 014: Tag autocomplete (API and UI)

| | |
|---|---|
| Issue | #56 (part of #7; builds on specs 010, 012 and 013) |
| Status | Draft |
| Author | Spec agent |

## Problem

Users create near-duplicate tags ("backend", "back-end", "Backend") because they can't see what exists. The API needs a prefix search over tags, and the UI needs a tag input that suggests existing tags while typing. The UI has no tag input today (tags can only be set through the API), so this slice adds one to the new-task form.

## Acceptance criteria

Matching ignores case. A prefix is trimmed before use.

- **AC1**: Given tags `Backend` (3 tasks), `bar` (5), `Baz` (5), `band` (0) and `api` (9), when `GET /api/tags?prefix=ba`, then `200` with `bar`, `Baz`, `Backend`, `band` (most used first; ties by name ignoring case, then id), each as `{id,name,taskCount,color}`.
- **AC2**: Given `prefix=BA`, `prefix=ba` or `prefix=%20ba%20`, then the result is the same as AC1.
- **AC3**: Given more than 10 matching tags, then exactly the 10 most used are returned.
- **AC4**: Given `prefix=a_` or `prefix=%25` (`%`), when tags `a_b`, `axb` and `%off` exist, then `_`, `%` and `\` match literally (`a_` returns only `a_b`; `%` returns only `%off`). (amended at Gate 2, see #73: the original example used `100%`, which a prefix search cannot match.)
- **AC5**: Given a prefix nobody matches, or longer than 30 code points, then `200` with `[]`.
- **AC6**: Given an empty or blank `prefix=`, then the 10 most used tags are returned (same ordering).
- **AC7**: Given no `prefix` parameter, then `GET /api/tags` behaves as in spec 012 (all tags, by name, unlimited).
- **AC8**: Given the new-task form, when the user types in the "Tags" input, then after a short debounce (200 ms) the matching tags are fetched and shown in a listbox; typing again before a response arrives ignores the stale response.
- **AC9**: Given the suggestions are shown, then the input is a combobox: `role="combobox"`, `aria-expanded`, `aria-controls` the listbox, `aria-activedescendant` the highlighted option; options have `role="option"`; a polite live region announces the number of suggestions.
- **AC10**: Given the suggestions are shown, when the user presses ArrowDown/ArrowUp, then the highlight moves (wrapping); Enter adds the highlighted tag; Escape closes the list and keeps the text; Tab leaves the input without adding anything.
- **AC11**: Given text typed and no suggestion highlighted, when the user presses Enter or `,`, then the trimmed text is added as a tag (a new tag is allowed); Enter never submits the form while the input has text.
- **AC12**: Given an added tag, then it shows as a chip with a "Remove <name>" button; Backspace in the empty input removes the last chip; a tag already added (ignoring case) is not added twice; an 11th tag is refused with a visible message; names that are blank or over 30 code points are refused with a visible message.
- **AC13**: Given tags were chosen, when the task is created, then `POST /api/tasks` includes `tags` with the chosen names, and the chips and input are cleared after success; with none chosen, `tags` is omitted.
- **AC14**: Given a suggestion fetch fails, then the list closes, typing and adding free text still work, and the form stays usable (no error dialog).
- **AC15**: Given the whole flow, then it can be completed with the keyboard only (type, ArrowDown, Enter, Tab to "Add task", Enter).

## Design

- **persistence**: `TagRepository.searchByPrefix(String lowerPrefix, Pageable)` returning `TagUsage` rows: `where lower(t.name) like :p escape '\'` ordered by `taskCount desc, lower(t.name), t.id`. Reuses the count subquery of `findAllWithTaskCount`. No migration; the existing `ux_tag_name_lower` index is sufficient for this size (see risks).
- **domain**: `TagName.likePattern(String rawPrefix)` trims, lower-cases with `Locale.ROOT`, escapes `\`, `%`, `_`, appends `%`; returns empty when over 30 code points. No Spring imports.
- **application**: `TagService.suggest(String prefix)` (`@Transactional(readOnly=true)`), limit constant 10; over-long prefix returns `List.of()` without a query.
- **web**: `TagController.list` gets `@RequestParam(required=false) String prefix`; absent: existing behaviour, present: `suggest`. Same `TagSummaryResponse`. Update the OpenAPI annotation. No new DTOs, no entity leaves the web layer.
- **UI**: `tagsApi.suggest(prefix, signal)` in `tags.ts` (URL-encodes the prefix). New `TagInput.tsx` (combobox, chips via the existing `TagChip`), used by `TaskForm.tsx`; `NewTask` gains `tags?: string[]`. Suggestions already chosen are filtered out client-side. Debounce and abort via `AbortController` inside the component. Styling in the existing stylesheet; highlighted option is not shown by colour alone.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1, AC3, AC5, AC6 | Testcontainers | `TagSuggestIntegrationTest#ordersByUsageThenName`, `#limitsToTen`, `#noMatchReturnsEmpty`, `#blankPrefixReturnsMostUsed` |
| AC2 | WebMvc + Testcontainers | `TagControllerTest#prefixIsCaseInsensitiveAndTrimmed`; `TagSuggestIntegrationTest#caseInsensitive` |
| AC4 | unit + Testcontainers | `TagNameTest#likePatternEscapesWildcards`; `TagSuggestIntegrationTest#wildcardsMatchLiterally` |
| AC5 | unit | `TagServiceTest#overlongPrefixReturnsEmptyWithoutQuery`; `TagNameTest#likePatternEmptyWhenTooLong` |
| AC7 | WebMvc | `TagControllerTest#listWithoutPrefixReturnsAll` |
| AC8, AC14 | Vitest | `TagInput.test.tsx#debouncesAndShowsSuggestions`, `#ignoresStaleResponse`, `#fetchFailureKeepsInputUsable`; `tags.test.ts#suggestRequestShape` |
| AC9, AC10 | Vitest | `TagInput.test.tsx#exposesComboboxRoles`, `#arrowKeysMoveAndEnterSelects`, `#escapeClosesKeepsText`, `#tabAddsNothing` |
| AC11, AC12 | Vitest | `TagInput.test.tsx#enterAddsFreeText`, `#enterDoesNotSubmitForm`, `#noDuplicatesIgnoringCase`, `#limitsToTen`, `#rejectsInvalidNames`, `#backspaceRemovesLast`, `#removeButtonRemovesChip` |
| AC13 | Vitest | `TaskForm.test.tsx#submitsChosenTags`, `#omitsTagsWhenNone`, `#clearsTagsAfterCreate` |
| AC15 | Vitest | `TagInput.test.tsx#keyboardOnlyFlow` |
| all | ArchUnit | existing `ArchitectureTest` stays green |

## Out of scope

- Editing the tags of an existing task in the UI; autocomplete in the tag filter bar or Manage tags page (the Playwright journey is not extended).
- Fuzzy or substring matching, "did you mean" merging of near-duplicates, pagination beyond 10.
- Tag permissions, hierarchical tags.

## Risks and open questions

- **Scope of UI**: the issue says "the UI's tag input", but none exists. This spec adds one to the new-task form only. Reviewer to confirm that is the right place.
- **Empty prefix** returns the 10 most used (AC6) rather than `400` or all tags; chosen so focusing the input could later show popular tags. Reviewer to confirm.
- **Same endpoint**: `prefix` switches the meaning of `GET /api/tags` (limit and ordering change). Alternative is `/api/tags/suggest`; not chosen because the issue names `GET /api/tags?prefix=`.
- **Performance**: `lower(name) like 'x%'` cannot use the existing functional btree index under non-C collations, and the usage count is a subquery per tag. Fine for the expected tag count (hundreds); revisit with `text_pattern_ops` if it grows.
- **Case caveat**: `lower()` in Postgres and `Locale.ROOT` in Java can differ for exotic characters (as in specs 010 and 013).
