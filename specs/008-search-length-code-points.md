# Spec 008: Count search length in code points on the server

| | |
|---|---|
| Issue | #30 |
| Status | Draft |
| Author | Spec agent |

## Problem

The UI limits the search text to 100 code points (regex with the `u` flag), but the server counts UTF-16 units (`String.length()`). A query of 51 to 100 emoji passes the UI and gets a 400 from the server. Spec 005 also says the UI uses `URLSearchParams`, but the code uses `encodeURIComponent`.

## Acceptance criteria

- **AC1**: Given a trimmed query of exactly 100 emoji (200 UTF-16 units), when listing tasks, then the server accepts it (200).
- **AC2**: Given a trimmed query of 101 code points (emoji or ASCII), when listing, then the server returns 400 `ProblemDetail`.
- **AC3**: Given a query of 100 ASCII characters, then it is still accepted; surrounding whitespace still does not count (spec 005 AC8 unchanged).
- **AC4**: Given the UI, a 100-emoji search is sent, and a 101-code-point search is rejected client-side (no request), as today.
- **AC5**: Spec 005 text says the UI uses `encodeURIComponent`, and that length means code points.

## Design

- **application** `TaskService.list`: replace `text.length() > MAX_QUERY_LENGTH` with `text.codePointCount(0, text.length()) > MAX_QUERY_LENGTH`. Error message unchanged. No other layer changes.
- **UI**: no code change. Only add a Vitest case if none covers emoji at the boundary.
- **Limits**: the query is never stored. It is a bound LIKE parameter, so 100 emoji (at most 400 UTF-8 bytes, 200 UTF-16 units, after lower-casing and escaping at most about 800 units) hits no column limit, and the Spring request-line limits are far above this (about 1.2 KB URL-encoded).
- **specs**: `005-task-search.md` wording fixed (done in this PR). No migration.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1 | unit | `TaskServiceTest#acceptsQueryOf100Emoji` |
| AC1 | Testcontainers | `TaskApiIntegrationTest#searchWith100EmojiReturns200` (proves DB/URL limits) |
| AC2 | unit + WebMvc | `TaskServiceTest#rejectsQueryOf101CodePoints`, `TaskControllerTest#overlongEmojiSearchReturns400` |
| AC3 | unit | existing `TaskServiceTest#acceptsQueryOfExactlyMaxLength`, `#lengthLimitAppliesAfterTrimming` |
| AC4 | Vitest | `App.test.tsx` or `tasks.test.ts`: 100-emoji accepted, 101 rejected |
| AC5 | review | spec diff |

## Out of scope

- Grapheme clusters (e.g. family emoji, flags): code points are the agreed unit, matching the UI.
- Other length limits (title, description) and any change to the UI regex.

## Risks and open questions

- A code point is not a user-perceived character; a 100-code-point query may look shorter. Reviewer to confirm that matching the UI is enough.
