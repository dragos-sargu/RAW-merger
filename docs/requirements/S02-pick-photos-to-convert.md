# S2. Pick photos and convert them

- **Requirement:** Accepted (0011) · **Build:** Works
- **Rests on:** 0004, 0006, 0011, 0012
- **Screens:** M3 Gallery

**When** I know which photos I won't edit, **I want** to select them in one grid and press one button, **so that** converting takes no thought.

**Steps:** open the app → M3 → select → Convert → M6.

## Acceptance criteria

1. The app opens on M3, with no toolbar: a grid of every photo with a RAW (RAW-only and RAW+JPEG/HEIC), newest first, grouped by month. Hidden photos are included.
2. Shared Library photos are not shown. Edited photos are shown and converted with their edit baked in.
3. Without Photos access, M3 shows one line and an Allow access button instead of the grid.
4. Click selects, shift-click selects a range, a month's Select selects the month; keyboard works (arrows, shift, space).
5. With a selection, a floating bar shows "N selected", the space freed, the extra iCloud space the run needs until Recently Deleted is emptied, the Mac disk it needs, and Convert. Above 500 it says "Up to 500 at a time" and Convert is disabled.
6. Convert starts at once with the quality from Settings; there is no review step.
7. If the run can't start (not enough disk for the backup and downloads), the bar says why in one line.
8. About 2 s after the selection stops changing, the originals of the newest selected photos not yet on the Mac start downloading through Photos, at most 20 photos or 1 GB at a time; deselected photos' downloads are cancelled. The app writes no files of its own for this (0012).
9. Proposed (0015): photos in the keep album are greyed out with a "Kept" label, and click, shift-click, a month's Select and the keyboard never select them.
10. Proposed (0015): without a keep album, a sheet asks for one on the first launch. Convert asks while the album is missing or empty, until "Convert without keeping any".
