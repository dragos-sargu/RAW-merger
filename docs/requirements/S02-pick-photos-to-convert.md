# S2. Pick the photos to convert

- **Requirement:** Proposed · **Build:** Planned
- **Rests on:** 0004, 0005
- **Screens:** M2 Library, M3 Browse, M4 Photo

**When** I know which old photos I'll never edit, **I want** to find and pick them quickly, by month, album or size, **so that** I convert exactly those and nothing else.

**Steps:** M2 → Browse → filter → select (click, shift-click, a whole month or album) → Review batch.

## Acceptance criteria

1. M3 shows candidates newest first, grouped by month, each with a RAW badge and its RAW size.
2. Filters: year/month, pair or RAW-only, camera, album, favourites. Excluded photos are hidden unless "Show excluded" is on, then shown greyed with the reason and can't be selected.
3. A whole month or album can be selected in one click; the bar shows the selected count and the saving.
4. M4 shows a photo large with a Before/After toggle: how Photos shows it now, and the Apple render.
5. Keep RAW can be set on a photo, a selection or a month; those photos never appear as candidates again until unmarked.
