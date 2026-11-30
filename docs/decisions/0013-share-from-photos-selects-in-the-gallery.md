# 0013. Share from Photos selects the photos in the gallery

- **Status:** Accepted · 2026-11-30 (merging the PR that adds this file accepts it)
- **Area:** product, app, safety
- **Supersedes:** — (adds a way into M3 alongside 0011 item 1)

## Context

The owner picks photos in Apple Photos all the time and wants to hand them to RAW Merger from there. Photos has no
plugin system. Its Share menu is the only hook that takes many photos at once; Edit With takes one.

A Share extension doesn't receive the photos themselves. Photos exports the photos as files and passes those, so the
app has to find each original in the library again.

## Decision

1. RAW Merger adds a **Share extension**: in Photos, select photos ▸ Share ▸ RAW Merger.
2. The extension reads only each exported file's name, capture time (EXIF, with its time zone and fractions of a
   second) and size. It opens the app with those details and closes. It never touches the library.
3. The app **selects** the matching photos in the gallery (M3) and says in the banner how many of how many it
   selected. Nothing is converted until you press **Convert** (0004: you pick in the app; 0011 item 2: one button).
4. **Matching:** a shared file matches the photo with a RAW taken within the same second. When several were taken
   that second, the file name must pick exactly one. A file without a capture time matches by file name alone, when
   only one photo has it.
   - Anything that matches nothing (no RAW, or in the Shared Library) or more than one photo is left out and counted,
     never guessed.
5. If the gallery is still being read when the share arrives, the matching runs again when the scan finishes.

## Rejected

| Option | Why not |
|---|---|
| Convert right away when shared | Skips the in-app pick and the bar's space estimate (0004, 0011 item 2) |
| Edit With ▸ RAW Merger | One photo at a time |
| Match by file name only | Cameras reuse names (IMG_0001 again after 9999); capture time is far more specific |
| Read Photos' database for the selection | Unsupported; needs Full Disk Access |

## Consequences

- New story S10. M3 is now also reached from Photos' Share menu (`screens.md`).
- The extension has to be turned on once in System Settings ▸ General ▸ Login Items & Extensions ▸ Sharing (macOS asks
  nothing by itself).
- Whether Photos offers a file URL or image data, and which name it gives, is checked on the test album: the app saves
  what it received to `reports/share-last.json`.

## Conflict check

Read the vision, 0004, 0006 and 0011, S2 and `screens.md`.

- **0004:** kept. Selection is not conversion; the owner still presses Convert.
- **0006:** kept. Shared Library photos aren't in the gallery, so they can't match.
- **0011 item 1** (the gallery is the app): kept. Share only fills its selection.

No conflict.
