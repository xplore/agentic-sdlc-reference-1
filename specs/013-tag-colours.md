# Spec 013: Tag colours and chips

| | |
|---|---|
| Issue | #55 (part of #7; builds on specs 010 and 012) |
| Status | Draft |
| Author | Spec agent |

## Problem

Tags are plain text, so they are hard to scan in a long task list. Each tag gets a colour from a fixed, accessible palette. The colour is chosen automatically from the tag name, can be changed on the Manage tags page, and tasks show their tags as coloured chips.

## Acceptance criteria

Palette (keys, in this order; hex is the chip background; chip text is white `#FFFFFF`; ratio is WCAG contrast with the text):
`blue #1D4ED8` (6.70), `green #15803D` (5.02), `red #B91C1C` (6.47), `purple #7E22CE` (6.98), `orange #C2410C` (5.18), `teal #0F766E` (5.47), `pink #BE185D` (6.04), `slate #475569` (7.58). All are at least 4.5:1 (WCAG AA, normal text).

Default colour: `palette[ (first byte of SHA-256(UTF-8 bytes of name lower-cased with Locale.ROOT) & 0xFF) mod 8 ]` (amended at Gate 2, see #70).

- **AC1**: Given the palette, then it has exactly 8 keys, in the order above, and the UI hex values give a contrast ratio of at least 4.5 with white for each.
- **AC2**: Given a tag name, when a tag is created, then its colour is the default colour for that name; `Backend` and `backend` give the same colour; a fixed set of names has pinned expected keys (e.g. computed once from the rule above and hard-coded in the test).
- **AC3**: Given tags that existed before the migration, when it runs, then each has the default colour for its name (the SQL gives the same key as the Java rule).
- **AC4**: Given a tag, when `GET /api/tags`, `PUT /api/tags/{id}` (rename) or a task response is returned, then each tag has `color` (a palette key) next to `id` and `name`.
- **AC5**: Given a tag, when it is renamed, then its colour is unchanged (it does not follow the new name's hash).
- **AC6**: Given a tag, when `PUT /api/tags/{id}/color` with `{"color":"teal"}`, then `200` with `{id,name,taskCount,color:"teal"}`, and later reads show `teal`. Setting the current colour again is `200`.
- **AC7**: Given a body with a colour that is not a palette key (`"#ff0000"`, `"Blue"`, `""`, `"chartreuse"`), a missing `color`, or `{"color":null}`, then `400` `application/problem+json` and the colour is unchanged.
- **AC8**: Given an unknown tag id, when setting the colour, then `404` `application/problem+json`.
- **AC9**: Given a colour change, then task `updatedAt` and `version` are unchanged (as in spec 012 AC11).
- **AC10**: Given a task with tags, when the task list is shown, then each tag is a chip with the tag name, with the background of its palette colour and white text.
- **AC11**: Given the Manage tags page, then each tag row shows its current colour and a picker of the 8 colours (buttons with accessible names such as "Teal", the current one `aria-pressed="true"`).
- **AC12**: Given the user picks a colour, then `PUT /api/tags/{id}/color` is called and the row shows the new colour; given a problem response, its `detail` is shown next to that tag and the old colour remains; given a non-problem error, a generic error is shown.
- **AC13**: Given the user returns from Manage tags to the main page after a colour change, then the task list is refetched so the chips are not stale (spec 012 AC18).
- **AC14**: Given a colour is not conveyed by colour alone, then every chip also contains the tag name as text.

## Design

- **Migration** `V6__tag_color.sql`: `ALTER TABLE tag ADD COLUMN color VARCHAR(16)`; backfill with `UPDATE tag SET color = (ARRAY['blue','green','red','purple','orange','teal','pink','slate'])[get_byte(sha256(convert_to(lower(name), 'UTF8')), 0) % 8 + 1]`; then `SET NOT NULL`. V1–V5 untouched. The implementer checks the SQL result against the Java rule in the Testcontainers run (AC3).
- **domain**: enum `TagColor` (keys lower-case, order as above) with `forName(String)` (exact lower-case key, else `IllegalArgumentException`) and `defaultFor(String name)`. `Tag.create` sets `TagColor.defaultFor(normalized name)`; new `Tag.changeColor(TagColor)`; `rename` leaves colour alone. No Spring imports.
- **application**: `TagService.changeColor(long id, String color)` (`@Transactional`), unknown id throws `TagNotFoundException`; the colour is parsed before loading anything. `TagSummary` gains `color`. Tasks are not loaded or saved.
- **web**: `PUT /api/tags/{id}/color`, body record `ChangeTagColorRequest(@NotNull String color)`. `TagSummaryResponse` and `TaskDtos.TagResponse` gain `String color`. Invalid colour maps to `400` ProblemDetail through `ApiExceptionHandler`. OpenAPI annotations like the existing endpoints. The existing rename request is unchanged.
- **UI**: `web/src/tagColors.ts` holds the palette (key, label, hex) and `TAG_TEXT = '#FFFFFF'`. New `TagChip` component used in `TaskList.tsx`. `TagManager.tsx` gets the swatch picker. `tagsApi.changeColor(id, color)` in `tags.ts`; `tasks.ts` types gain `color`. The main page uses the existing "refetch on return" path from spec 012. Unknown keys from the server fall back to `slate`.

## Test plan

| AC | Test type | Where |
|---|---|---|
| AC1 | unit + Vitest | `TagColorTest#hasEightKeysInOrder`; `tagColors.test.ts#everyColourHasAaContrastWithWhite` |
| AC2 | unit | `TagColorTest#defaultIsStableAndCaseInsensitive`, `#defaultMatchesPinnedExamples`; `TagTest#createSetsDefaultColour` |
| AC3 | Testcontainers | `TagColorMigrationIntegrationTest#backfillMatchesJavaDefault` (inserts rows at V5 via Flyway `target`, migrates, compares) |
| AC4, AC5 | WebMvc + unit | `TagControllerTest#listIncludesColor`; `TaskControllerTest#taskTagsIncludeColor`; `TagServiceTest#renameKeepsColour` |
| AC6 | unit + WebMvc + Testcontainers | `TagServiceTest#changeColorStoresColour`; `TagControllerTest#changeColorReturns200`; `TagColorIntegrationTest#colourPersists` |
| AC7 | WebMvc + Testcontainers | `TagControllerTest#changeColorInvalidReturns400ProblemDetail` (parameterised over the listed values, missing and null); `TagColorIntegrationTest#invalidColourLeavesColourUnchanged` |
| AC8 | WebMvc | `TagControllerTest#changeColorUnknownReturns404` |
| AC9 | Testcontainers | `TagColorIntegrationTest#changeColorDoesNotTouchTasks` |
| AC10, AC14 | Vitest | `TaskList.test.tsx#showsTagsAsColouredChips`; `TagChip.test.tsx#showsNameAndColour` |
| AC11, AC12 | Vitest | `TagManager.test.tsx#showsColourPicker`, `#changesColour`, `#showsProblemDetailOnColourFailure`, `#showsGenericErrorOnColourFailure`; `tags.test.ts#changeColourRequestShape` |
| AC13 | Vitest | `App.test.tsx#refetchesTasksAfterColourChange` |
| all | ArchUnit | existing `ArchitectureTest` stays green |

## Out of scope

- Custom or hex colours, more than 8 colours, per-user themes, dark-mode palette.
- Colours on the tag filter bar (#53) and autocomplete (#56); creating a tag with a chosen colour.
- Tag permissions, hierarchical tags. Playwright journey extension.

## Risks and open questions

- **Answers to triage questions** (reviewer to confirm): existing tags are backfilled with the same name rule (AC3); the API accepts palette keys only, `400` otherwise (AC7); the palette and ratios are above.
- **Hash choice**: SHA-256 (amended at Gate 2, see #70; MD5 was flagged by SpotBugs) is used only as a stable, uniform spreader, not for security. Java and Postgres must agree; `lower()` in Postgres and `Locale.ROOT` in Java can differ for exotic characters (same caveat as spec 010), so AC3 is checked on a sample including non-ASCII names.
- **Colour does not follow renames** (AC5): a renamed tag keeps its colour. Alternative is to re-derive it; not chosen as it would surprise users who picked a colour.
- **Hash collisions**: with 8 colours different tags often share one; this is accepted, users can change it.
- **White text only**: if a lighter palette is wanted later, the text colour must become part of the palette entry.
