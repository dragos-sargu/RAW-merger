# 0011. Gallery first, one run at a time, nothing on screen that isn't needed

- **Status:** Proposed · 2026-11-30
- **Area:** product, design
- **Supersedes:** 0010

## Context

The owner reviewed the first screen designs: too much noise and padded copy. The Library and Batches screens aren't
needed; the gallery is the best first screen. One run at a time; if it goes wrong, a persistent notice offers recovery.
Quality is picked automatically from Settings.

## Decision

1. **The gallery is the app.** It opens on a grid of the photos that can be converted (RAW-only and RAW+JPEG/HEIC),
   newest first, by month. Edited and Shared Library photos are not shown (0006, 0007). No stats, no quick picks,
   no filters.
2. **Select, then one button.** Click, shift-click, or a month's Select. A floating bar shows "N selected · X GB" and
   **Convert**. Up to 500 photos per run.
3. **One progress screen** leads the run to the end: Convert → Check → Delete originals → Empty Recently Deleted →
   Done. Only the current step has words and a button. The Recently Deleted step ends with a confirm button
   ("I've deleted them"): no app can delete from Recently Deleted, so the button records that you did it in Photos
   and the app checks the originals are gone. Delete originals stays a button you press, and macOS asks
   (0004). Space and disk problems appear only when they block, as one line at Convert.
4. **One run at a time, no history.** A run that didn't finish (power cut, quit, a step left undone) shows a banner
   on the gallery until it's resolved: **Resume** or **Undo** (0008's roll back).
5. **Settings** holds Quality (with the comparison, 0009) and RAW backup (on, folder). Runs use them without asking.
   **The RAW backup is temporary**: it protects a run until the copies pass their check and the originals are in
   Recently Deleted, then the app deletes it. From then on Recently Deleted is the safety net (30 days, restore by
   hand in Photos). This replaces 0008's "kept until the owner removes it". No backup list in Settings.
6. **Next-day check** runs by itself; you hear about it only if something's wrong, via a notification and the banner.
7. Kept from 0010: RAW-only photos in v1; "Delete originals" wording; Automation permission asked only when a run has
   titles or keywords; hidden photos included.

## Rejected

| Option | Why not |
|---|---|
| Library screen with savings and quick picks (0010) | Noise; the gallery already shows what can be converted |
| Review screen before converting | Its facts are either obvious (count, size) or only matter when they block |
| Batches / History | One run at a time; a failed run is handled by the banner |
| Before/after preview per photo | Not needed to pick; quality is judged once in Settings |

## Consequences

Screens: M3 Gallery, M6 Progress, M12 Settings. M1, M2, M4, M5, M7–M11 are dropped or folded in (`screens.md`).
Stories S1 and S3 rejected; S2, S4–S7 rewritten.

## Conflict check

0004 (pick, check, confirm delete): kept, the Progress screen holds each step. 0008 (resume / roll back): kept, via the
banner; the backup is now deleted once the run is safe. 0009 (quality setting): kept. 0010: superseded; items 1, 6, 7, 8 carried over.
