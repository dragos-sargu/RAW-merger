# 0011. Gallery first, one run at a time, nothing on screen that isn't needed

- **Status:** Accepted · 2026-11-30 (PR #13)
- **Area:** product, design
- **Supersedes:** 0010, 0007

## Context

The owner reviewed the first screen designs: too much noise and padded copy. The Library and Batches screens aren't
needed; the gallery is the best first screen. One run at a time; if it goes wrong, a persistent notice offers recovery.
Quality is picked automatically from Settings.

## Decision

1. **The gallery is the app.** It opens on a grid of the photos that can be converted (RAW-only and RAW+JPEG/HEIC),
   newest first, by month. Shared Library photos are not shown (0006). No stats, no quick picks, no filters, no
   toolbar: the photos run edge to edge under the window controls.
2. **Select, then one button.** Click, shift-click, or a month's Select. A floating bar shows "N selected", the space
   freed, the space the run needs on the way (extra iCloud for the copies until Recently Deleted is emptied; Mac disk
   for downloads), and **Convert**. Up to 500 photos per run.
2a. **Edited photos are included** (supersedes 0007): their copy is Photos' rendered edit (the content editing
   input's full-size image), saved as HEIC at the chosen quality. The edit is baked in and can no longer be undone.
3. **One progress screen** leads the run to the end: Convert → Check → Delete originals → Empty Recently Deleted →
   Done. Only the current step has words and a button. The Recently Deleted step ends with a confirm button
   ("I've deleted them"): no app can delete from Recently Deleted, so the button records that you did it in Photos
   and the app checks the originals are gone. **Delete originals has no button of its own**: once every copy
   passed, the app asks to delete the checked originals and macOS shows its own confirmation, which is the only one
   (0004 item 3). Cancelling it leaves the run waiting on this step, with a Delete originals button to try again. Space and disk problems appear only when they block, as one line at Convert.
4. **One run at a time, no history.** A run that didn't finish (power cut, quit, a step left undone) shows a banner
   on the gallery until it's resolved: **Resume** or **Undo** (0008's roll back).
5. **Settings** is the native macOS Settings window (app menu, ⌘,) and holds only Quality (with the comparison,
   0009). Runs use it without asking.
5a. **The RAW backup is per photo and automatic**: a photo's RAW is copied to a temporary folder just before it is
   converted and deleted as soon as its copy passes the check. Copying a 20 MB file takes a fraction of the render
   time, so this costs nothing noticeable and needs at most a few photos' worth of disk. No setting, no folder to pick.
   Recently Deleted is the safety net after that (30 days, restore by hand). This replaces 0008's backup folder.
5b. **Converted photos are tagged**: every copy joins an album "Converted by RAW Merger" (PhotoKit, no extra
   permission), and its file carries the app's XMP tag.
5c. **Keep Recently Deleted clean**: originals are deleted only at the end, after every copy passed. Undo before that
   deletes only this run's copies, which macOS also puts in Recently Deleted (no app can delete permanently); the
   progress screen says how many and they are the newest items there. Resume is offered first so Undo is rarely needed.
6. **Next-day check** runs by itself; you hear about it only if something's wrong, via a notification and the banner.
7. Kept from 0010: RAW-only photos in v1; "Delete originals" wording; Automation permission asked only when a run has
   titles or keywords; hidden photos included.
8. Space and disk problems appear only when they block, in the floating bar.

9. **Apple HIG, Liquid Glass**: glass only on the floating control layer (the selection bar, the last-run banner);
   the gallery, progress steps and Settings are plain content. Regular glass for anything with text; one prominent
   (tinted) action per surface, on the trailing side; a scroll-edge blur under the window controls instead of a
   toolbar; capsule buttons concentric with their bar; no tinted glass; Settings is a standard window.

## Rejected

| Option | Why not |
|---|---|
| Library screen with savings and quick picks (0010) | Noise; the gallery already shows what can be converted |
| Review screen before converting | Its facts are either obvious (count, size) or only matter when they block |
| Batches / History | One run at a time; a failed run is handled by the banner |
| Before/after preview per photo | Not needed to pick; quality is judged once in Settings |
| A floating Settings button | Mac apps open Settings from the app menu and ⌘,; a button would be the only control on the gallery |
| A backup folder kept for 10 days or a run | Originals stay untouched until the end and Recently Deleted keeps them 30 days; a long-lived copy only uses disk |
| Tagging with a keyword | Needs the Automation permission for every run; an album needs none |
| Deleting undone copies permanently | No API; macOS always moves them to Recently Deleted |
| An in-app Delete originals button before macOS's dialog | Two confirmations for one act; macOS's dialog can't be skipped and already names the count |

## Consequences

Screens: M3 Gallery, M6 Progress, M12 Settings. M1, M2, M4, M5, M7–M11 are dropped or folded in (`screens.md`).
Stories S1 and S3 rejected; S2, S4–S7 rewritten.

## Conflict check

0004 (pick, check, confirm delete): kept, the Progress screen holds each step. 0008 (resume / roll back): kept, via the
banner; the backup is now deleted once the run is safe. 0009 (quality setting): kept. 0010: superseded; items 1, 6, 7, 8 carried over.
