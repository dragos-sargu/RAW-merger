# 0012. Cancel a run from the Progress screen; fetch selected RAWs while you select

- **Status:** Accepted · 2026-11-30 (merging the PR that adds this file accepts it)
- **Area:** product, design, safety
- **Supersedes:** — (adds to 0011 items 3 and 4)

## Context

The owner's first real run (401 photos) showed "about 28 min left". Rendering takes about 0.5 s per photo, or
0.2 s with three at once (`--render-timing`). Most of the rest is waiting for Photos: downloading the RAW from iCloud
when the Mac keeps only small versions, and saving each copy. The build that overlaps these is in PR #21, with no new
behaviour.

The owner asked for two more things:

1. **Cancel during a run.** It reverts everything done so far and cleans up the backup. Today a run can only be paused
   on M6. Undo exists only on the gallery's banner, once the run has stopped (0011 item 4).
2. **Fetch while selecting.** Start getting the selected photos' RAWs from iCloud while you are still picking, so
   Convert starts on photos that are already on the Mac.

## Decision

1. **Cancel… on M6**, next to Pause, while the run is in Convert, Check, or Delete originals before macOS's dialog
   was confirmed. It stops the run, then does what Undo does (0008 roll back, 0011 item 5c):
   - deletes the copies this run made (macOS confirms; they go to Recently Deleted, and M6 says how many and that
     they are the newest items there);
   - leaves every original as it was;
   - deletes the run's RAW backups and HEICs and the journal.

   If macOS's dialog is cancelled, the run stays paused on M6 and nothing was deleted. Once originals have been
   deleted, Cancel is not offered: the banner's Undo… path applies, which asks to recover the originals first.
2. **Fetch while selecting.** About 2 seconds after the selection stops changing, the app asks Photos to download
   the originals of the newest selected photos that aren't on the Mac yet, up to 20 photos or 1 GB at a time, one
   or two at once.
   - Photos keeps them in its own library storage. The app writes no files of its own, so 0011 item 5a (the per-photo
     backup) is unchanged.
   - Deselecting a photo cancels its download if it hasn't finished. Photos may later remove downloaded originals
     again when it needs space, as it always does.
   - The bar's "needed on this Mac" already counts the downloads. No new text on screen.

## Rejected

| Option | Why not |
|---|---|
| Cancel that keeps the copies made so far | That's Pause; the owner asked for a full revert |
| Cancel without macOS's dialog | Impossible: every delete of a photo goes through it (0004) |
| Prefetch into the app's own backup folder | Breaks 0011 item 5a (backups only just before converting, a few at a time); an extra copy of each RAW |
| Prefetch every selected photo | A 500-photo selection could pull ~10 GB onto the Mac before you press Convert |

## Consequences

- M6 gets a second button while converting, which loosens 0011 item 3 ("only the current step has a button") for
  this one case. Pause stays the default, and Cancel… is the secondary button.
- S4 gains criterion 10 (Cancel), and S2 gains criterion 8 (fetch while selecting).
- The undone copies sit in Recently Deleted for 30 days unless emptied by hand. No app can delete them for good.

## Conflict check

Read the vision, 0004, 0008, 0011, S2, S4 and `screens.md`.

- **0011 item 3** says only the current step has a button. Cancel adds a second one on M6; this decision says so.
- **0011 item 4** puts Undo only on the banner. Cancel is the same undo, offered earlier.
- **0011 item 5a** (backups) is unchanged, because prefetch uses Photos' own storage.
- **0004** (macOS confirms every delete) holds.

No other conflicts.
