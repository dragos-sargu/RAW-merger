# RAW Merger: user flows (detailed spec)

> **Superseded in part by [0011](decisions/0011-gallery-first-one-run.md) (accepted):** the app is now a gallery, one
> Convert button and one Progress screen; the Library, Review, Batches and History steps below are dropped. Kept for
> the reasoning behind each step.

Status: draft, 2026-11-29. The stories and acceptance criteria are in `requirements/` and the screen map in
`screens.md`; this file is the step-by-step detail behind them. Built on [FINDINGS.md](FINDINGS.md) and
[RISKS.md](RISKS.md). Nothing here is built yet. Questions marked **Q** were settled in the PRD review: see decisions 0008–0010.

## The one-line promise

Pick photos, see what you will save, convert them, check the result, then remove the originals yourself.
Nothing is deleted that you did not pick, and no original is deleted before its copy is checked.

## Main flow

```mermaid
flowchart LR
  A[Open app] --> B[Scan library]
  B --> C[Browse and pick]
  C --> D[Review batch]
  D --> E[Convert]
  E --> F[Verify copies]
  F --> G[Delete originals]
  G --> H[Empty Recently Deleted in Photos]
  H --> I[Confirm space freed]
  I --> J[Re-check after 24 h]
  F -- copy failed --> X[Original kept, listed as failed]
```

### 1. First launch

1. Welcome screen: what the app does, in three lines, and what it never does (delete without asking).
2. Photos access prompt (full library, read/write). If denied: a screen explaining why it is needed, with a button to
   System Settings.
3. **Q1:** ask for Automation access to Photos now (needed to copy titles, captions and keywords), or only the first
   time a batch has any? Proposal: only when needed, since almost no photos have them.
4. Ask for the current iCloud Photos usage (typed in, from System Settings > Apple Account > iCloud) to show a
   before/after. Optional, skippable. There is no API for this.

### 2. Scan

1. Scan runs automatically (read-only), with progress. 40,000 photos took a couple of minutes in the PoC.
2. Result screen: **potential savings** up top, then the breakdown:
   - RAW+JPEG pairs: count and RAW size (today 2,911 / ~57 GB)
   - RAW-only photos: count and size (7,188 / 150 GB)
   - Excluded, with reasons: edited, in Shared Library, marked "keep RAW", already converted
3. Results are cached; a Rescan button refreshes. Photos added later show up on the next scan.

### 3. Browse and pick

1. Grid of thumbnails, newest first, grouped by month. Each tile shows a RAW badge and its RAW size.
2. Filters: year/month, pair vs RAW-only, camera, album, favorites, size. Excluded photos are hidden by default,
   with a toggle to see them greyed out with the reason.
3. Picking: click, shift-click, select a whole month or album, or "biggest 100".
4. Open a photo: large preview, with a before/after toggle (current look vs Apple RAW render) so you can see a pair's
   look change before committing.
5. **Keep RAW**: mark a photo (or month) so it never shows up as a candidate again. Stored by the app, not in Photos.
6. The selection becomes a **batch**, which has a name (default: date) and lives until it is finished or discarded.
7. **Q2:** cap batch size? Proposal: 500 for the first versions.

### 4. Review batch

One screen, everything known before anything happens:

- Count, RAW space freed, HEIC space added, **net saving** (estimate: HEIC ~15% of RAW size).
- Format: Apple RAW render, HEIC 90 (the decided default). **Q3:** keep this as a setting, or fixed?
- Warnings, each with the photos listed:
  - "Look will change" for pairs (Photos shows the camera JPEG today; the copy shows Apple's render).
  - Photos with title, caption or keywords (copied via AppleScript).
  - Photos in regular albums (copies are added to the same albums).
  - Named people may need re-confirming (see Faces below).
- Options: export the RAW files to a folder first (**Q4:** on or off by default?).
- Big button: **Convert N photos**. Nothing is deleted at this step.

### 5. Convert

1. Per photo: download the RAW if it is only in iCloud, render with Apple's RAW engine, save HEIC 90 with the RAW's
   date, camera, lens and GPS, create the new photo with the same date, location, favorite, hidden flag, albums,
   title, caption and keywords.
2. Progress with a running count and time left. Pause and resume. Safe to quit: a journal on disk records each step,
   and the app resumes without making second copies.
3. Mac must stay awake; the app keeps it awake while converting.
4. Failures (download failed, render failed) are listed; their originals are simply left alone.

### 6. Verify copies

1. Right after converting, and again after a short wait (a few minutes, since Photos re-linked identical files
   within minutes in the PoC): each copy exists, has no RAW, has the right date, albums and favorite.
2. Result: "N copies OK, M failed". Only OK copies unlock their originals for deletion.
3. A side-by-side view of a few random copies vs originals, for a human sanity check.

### 7. Delete originals

1. Button: **Move N originals to Recently Deleted**. macOS shows its own confirmation dialog.
2. Copies whose check failed: their originals are not included, ever.
3. Space is **not** freed yet; the app says so clearly.

### 8. Empty Recently Deleted

No API exists, so this is a guided manual step:

1. The app shows exactly how many items to remove and their date range.
2. "Open Photos" button; short instructions: Recently Deleted > select those items > Delete.
   **Q5:** also offer "Delete All" for people who know their Recently Deleted holds nothing else?
3. The app watches and ticks the step off when the originals are gone (the PoC could see Recently Deleted on this
   macOS version via a private album type; if that stops working, the user confirms by hand).

### 9. Confirm space freed

1. Ask for the new iCloud usage (optional) and show before/after.
2. Batch goes to History with: photos, space freed, date, any failures.

### 10. Re-check after 24 hours

1. A notification the next day: "Check that your converted photos stayed as they are."
2. Re-runs verify on that batch: copies still present and RAW-free, originals not restored.
3. Anything odd is flagged on the batch in History.

## Edge cases

| Case | How many here | Flow |
|---|---|---|
| **Edited photos** | 55 pairs | Excluded for v1. Later option: render with your edit baked in (from Photos' edited version), clearly marked "edit can no longer be undone". **Q6:** worth doing in v1? |
| **RAW-only photos** | 7,188, 150 GB | Same flow, same format. The review screen notes there is no camera JPEG to keep. **Q7:** in v1, or pairs first? |
| **iCloud Shared Library** | 55 pairs, 1.0 GB | Excluded. Converting would move the photo out of the Shared Library (other participants lose it) and may not free your storage. Shown greyed out with that reason. |
| **Shared albums** | 0 pairs affected | Shared album items are separate copies; nothing to do. |
| **Regular albums** | 194 pairs | Copy is added to the same albums automatically. |
| **Smart albums, Memories, Featured** | unknown | Smart albums re-match on their own. Memories may lose a photo; noted on the review screen. |
| **Named faces** | unknown | Photos re-detects faces; auto-recognized people should come back, hand-named faces may not. **Pending: Viorel's manual check of a few converted test photos.** |
| **Photos only in iCloud (optimized storage)** | many | RAW is downloaded during convert; needs disk space and time. Show the download size in review. |
| **Hidden photos** | few | Copies stay hidden; the Hidden album needs to be unlocked for the scan to see them (**Q8:** include hidden at all?). |
| **"Use RAW as Original" pairs** | 0 | Nothing special now that both kinds use the Apple render. |
| **Already converted photos** | - | Recognized by the app's tag and journal; never offered again. |
| **Mac sleeps / app quits mid-batch** | - | Resume from the journal. |
| **Photo changed in Photos mid-batch** | - | Re-checked right before delete; if the original changed after its copy was made, it is skipped. |

## Still to close before building

- **HEIC 90 end-to-end test.** The live test that proved space is freed used JPEG copies. A small batch (10-20 photos)
  through the HEIC 90 path is needed to confirm: no re-pairing, space freed, metadata and albums kept.
- **Faces check** on a few of the 254 converted test photos (manual, in Photos).
- **24-hour re-check** of the first test batch, scheduled for 2026-11-30.

## Out of scope for v1 (proposal)

- Automatic "convert everything older than X" rules.
- Moving copies back into the Shared Library.
- Anything outside Apple Photos (Lightroom, folders on disk).
