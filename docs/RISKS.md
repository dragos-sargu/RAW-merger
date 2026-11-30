# What doesn't carry over, and risks

Running list. Each item says what is lost or at risk, how many photos it affects in this library, and the plan.
Status: **[verified]** tested here, **[docs]** from Apple docs, **[hypothesis]** not tested yet.

## Metadata

| Item | Carried over? | Affected in this library | Notes |
|---|---|---|---|
| Pixels, EXIF, GPS inside the JPEG | Yes, lossless (a JPEG comment is added, every other byte stays) | all | **[verified]** |
| Camera maker notes, HEIC copies | Partly. The fields ImageIO reads (lens, focus, picture settings such as Fujifilm's film simulation) are kept as XMP; the rest of the block is lost, and so is the camera's serial number, on purpose | all | **[verified]** on one Fujifilm RAF |
| Date, location, favorite, hidden | Yes, copied via PhotoKit | all | **[verified]** date and favorite on 254 copies |
| Regular albums | Yes, copy is added to every album the original was in | 194 of 3,165 pairs are in at least one album | **[verified]** for the test album; other albums use the same code |
| Title, caption, keywords | Yes, via Photos AppleScript (no PhotoKit API) | 0 pairs (26 of 40,522 items in the whole library have any) | Code added, not yet run on a real copy |
| Shared albums | Not affected | 0 pairs: shared album items are separate copies with their own IDs | **[verified]** by scan. Deleting a library original leaves the shared album copy in place |
| Named people / faces | Partly, by Photos re-recognition | unknown | See below |
| Edits (adjustments) | No. Edited pairs are skipped | 55 of 3,165 pairs (11 in the test batch) | Plan: flatten the edit into the new JPEG, opt-in |
| Memories, Featured Photos, "Don't feature" | No API | unknown | Photos rebuilds Memories on its own; old Memories may lose a photo |
| iCloud Shared Library membership | **No.** PhotoKit creates new assets in the personal library and has no API to put them in the Shared Library | 55 of 2,911 pairs (1.0 GB of RAW; 48 from 2026, 7 from 2022). None were in the first test batch | **[verified]** count via the private `participatesInLibraryScope` flag. Plan: skip these by default; see below |
| Original import date ("date added") | No. The copy's "date added" is the conversion day | all | Photos' "Recently Added" sort changes |
| Live Photo / burst | Not applicable: pairs are stills | 0 | |

### Faces and named people

Photos runs face detection again on every new photo, so faces are found automatically. A named person is
assigned only when Photos is confident the face matches that person's existing face group. **[docs + hypothesis]**

- Faces Photos recognized automatically before will most likely be recognized again.
- Faces you tagged by hand because Photos did not recognize them will probably come back unnamed.
- Indexing runs in the background and can take hours after a batch, longer on a large library.

Not verified yet: PhotoKit has no face API, and reading the Photos database needs Full Disk Access.

### iCloud Shared Library

Converting a Shared Library pair would move the photo out of the Shared Library: the copy lands in your personal
library and the original (shared) asset is deleted, so the other participants lose it. Shared Library storage counts
only against the iCloud storage of the person who created the Shared Library, so if that is not you, converting
would *add* to your storage instead of freeing it. **[docs + hypothesis]**

Plan: detect Shared Library pairs (private flag `participatesInLibraryScope`) and skip them by default. A later
option could ask you to move the copy back with Photos' own "Move to Shared Library" command, which has no API.

## Risks of running the app

- **Space is only freed after Recently Deleted is emptied.** Until then usage goes up by the JPEG size. No API for this step.
- **Photos re-pairs identical bytes.** If the hash change step is skipped or fails, the copy gets its RAW back and
  nothing is freed. The verify step must check every copy is JPEG-only before originals are deleted.
- **iCloud could restore a RAW later.** Not seen so far; re-verify after 24 hours. **[to re-check 2026-11-30]**
- **Undocumented APIs.** File size (`fileSize` via KVC) and the Recently Deleted smart album subtype are private.
  They may break in a macOS update. Only reporting depends on them, not deletes.
- **Lost metadata is permanent once Recently Deleted is emptied.** Anything in the tables above marked "No" is gone.
- **Private flags.** Shared Library detection also uses a private PhotoKit property; if it stops working the app must skip conversion rather than guess.
  The app does: Convert is off with a one-line reason when `participatesInLibraryScope` is missing.
- **More private properties in the app (2026-11-30).** All are looked up by name (`PrivatePhotos.swift`) and fall back
  to the safe choice when missing:
  - `title`, `hasKeywords`, `assetDescriptionWasSet` on `PHAsset`: tell whether a photo has a title, keywords or a
    caption, so the Automation permission is only asked for photos that have some. Missing → the app assumes yes.
  - `includeTrashedAssets` on `PHFetchOptions` and `trashed` on `PHAsset`: tell an original in Recently Deleted from
    one deleted for good, for "I've deleted them" and Undo. Missing → the step only completes when you confirm.
- **RAW-only conversion is a rendering choice.** The JPEG will not match what the camera would have produced.
- **Pairs change look (decided).** With the Apple RAW HEIC default, a converted pair shows Apple's rendering instead of the camera JPEG Photos showed before, and the camera JPEG is gone once Recently Deleted is emptied.
- **Camera JPEG vs RAW look.** For pairs we keep the camera JPEG, which can look quite different from Apple's RAW
  render (PSNR ~19-22 dB on two samples). Photos shows the JPEG for pairs unless "Use RAW as Original" is set, so
  for most pairs nothing visible changes. No pair in this library uses RAW as original (0 of 3,165).
