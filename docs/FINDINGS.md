# How iCloud Photos handles RAW+JPEG pairs

Working notes for the PoC. Status of each claim is marked **[verified]**, **[docs]** or **[hypothesis]**.

## Data model

- A camera RAW+JPEG pair is **one PHAsset with two original resources**: the JPEG as `.photo` and the RAW as
  `.alternatePhoto`. If the user picked "Use RAW as Original", the roles swap. **[docs]**
- iPhone ProRAW is different: it is a single DNG (`.photo`), not a pair. Dropping its RAW means dropping the photo.
  The inventory reports these separately as "RAW-only". **[docs]**
- PhotoKit has **no API to remove one resource** from an existing asset. Editing (`PHContentEditingOutput`) adds a
  rendered version and keeps all originals, so it uses more space, not less. **[docs]**
- So the only way to drop the RAW is: create a new JPEG-only asset, then delete the original asset. **[docs]**

## Why the friend's delete-and-reimport failed

Two likely causes, both consistent with Apple Community reports:

1. **Recently Deleted.** A deleted photo stays in Recently Deleted for ~30 days and keeps using iCloud space until
   that album is emptied. Deleting the pair alone frees nothing right away. **[docs]**
2. **Import duplicate check.** When Photos *imports* a file (drag-in, File > Import), it checks for duplicates,
   including items in Recently Deleted, and can offer to recover the original. Recovering brings back the full
   RAW+JPEG asset, which matches "Apple restored both". Photos also re-pairs a JPEG with a same-named RAW in the
   same folder on import. **[hypothesis, community reports]**

## How Photos detects the "duplicate" (verified 2026-11-29)

Creating a JPEG-only asset through PhotoKit with **byte-identical** JPEG/HEIC data gets the RAW re-attached within
seconds to minutes, and even a renamed file is reverted to the original name. Photos evidently matches on file
content (a fingerprint/hash of the resource) and links the new asset to the existing original, RAW included.
This explains the friend's results: the re-uploaded JPEG was the same file, so Photos treated it as the same photo.

Adding one XMP tag losslessly (`CGImageDestinationCopyImageSource`, no pixel re-encode) changes the hash, and the
copy stays JPEG-only. See [TEST-LOG.md](TEST-LOG.md).

That rewrite keeps the pixels but not all metadata: on Fujifilm JPEGs it drops the maker notes (film simulation, focus
mode, AF info) **[verified 2026-12-01]**. A JPEG comment after the start marker changes the hash and keeps every other
byte, so JPEGs now get that instead.

## Plan for the PoC

Bypass the Photos import path completely:

1. Export the JPEG resource with `PHAssetResourceManager`.
2. Add an XMP tag losslessly so the file hash changes.
3. Create a new asset with `PHAssetCreationRequest`, JPEG only, copying creation date, location, favorite,
   hidden flag and album membership. PhotoKit creation does not run the import duplicate dialog. **[hypothesis]**
4. Delete the original asset (macOS asks for confirmation).
5. Empty those items from Recently Deleted in Photos (no public API for this step).
6. Check iCloud storage and re-scan after sync to confirm the RAW is gone and does not come back.

Open questions the test answers:

- Does iCloud ever re-attach the RAW to the new asset, or resurrect the original? **[to test]**
- Does iCloud storage actually drop by the RAW bytes after Recently Deleted is emptied? **[to test]**
- Does iCloud dedupe identical bytes server-side? If so, the new JPEG may cost nothing extra. **[to test]**

## Sources

- [Apple: PHAssetResource](https://developer.apple.com/documentation/photos/phassetresource)
- [Apple: PHAssetResourceType](https://developer.apple.com/documentation/photos/phassetresourcetype)
- [Apple Developer Forums: restoring a RAW+JPEG asset](https://developer.apple.com/forums/thread/18075)
- [Apple Community: Deleting RAW files from RAW&JPEG pairs in Photos for Mac](https://discussions.apple.com/docs/DOC-11311)
- [Apple Community: Photos says it's a duplicate on import but cannot find it](https://discussions.apple.com/thread/255273982)
- [Apple Community: Batch delete RAW when there is an associated JPEG](https://discussions.apple.com/thread/255721130?page=1)

## Phase 2: metadata, albums and RAW-to-JPEG (2026-11-29)

All probes in this section were read-only on the library (`--p2-meta-scan`, `--p2-convert-probe`, `--p2-compare`).
What doesn't carry over is tracked in [RISKS.md](RISKS.md).

**Metadata.** Title, caption and keywords have no PhotoKit API, but Photos' AppleScript dictionary reads and writes
them, and its media item `id` equals the PHAsset `localIdentifier`. Only 26 of 40,522 items have any of them, and
no pair does. The copy step now copies them via AppleScript when present. **[verified read; write not yet run]**

**Albums.** 194 of 3,165 pairs sit in at least one regular album; the copy step already adds the copy to each.
There are 20+ shared albums (4,183 items), but none of their items share an ID with a library pair: shared album items
are separate copies, so deleting a library original does not remove the photo from a shared album. PhotoKit also
reports `canAddContent = false` for every shared album, so the app could not add to them anyway. **[verified]**

**RAW to JPEG, for RAW-only photos.** 7 samples (4 unedited RAW-only: 3 Panasonic RW2, 1 DNG; 1 edited RW2; 2 pairs)
rendered six ways and compared at 1024 px against Photos' own export (`export ... without using originals`):

| Variant | Full resolution? | Match to Photos export (PSNR, unedited RAW-only) | Verdict |
|---|---|---|---|
| A. `requestImageDataAndOrientation`, current | Returns the RAW file itself for unedited RAW-only | n/a | Not a render |
| B. `requestImage` at max size | **No**: 2 of 4 came back as the 1920 px camera preview | 19-51 dB | Unreliable |
| C. Content editing input `fullSizeImageURL` | Returns the RAW for unedited; rendered JPEG with edits for edited | 40.7 dB (edited) | Good for edited photos |
| D. `CIRAWFilter`, default settings, Display P3 | Yes | **47-51 dB** (visually identical) | **Best for unedited RAW-only** |
| E. Embedded camera preview | No (1920 px, none in DNG) | 19-33 dB | No |
| F. Photos AppleScript export | Yes, but sRGB and large files (~70% of the RAW size) | reference | Exact, but slow and large |

Takeaways:
- `CIRAWFilter` with default settings is Apple's RAW engine and matches what Photos shows, at about a quarter of the
  RAW's size as JPEG q0.92, keeping EXIF and GPS. It ignores Photos edits.
- For an edited RAW-only photo, the content editing input gives the rendered edit (cropped size and all).
- The camera's own preview/JPEG often looks very different from Apple's render (e.g. a brighter, pinker sky).
  For pairs we keep the camera JPEG, which is what Photos already shows.

## Render test (2026-11-29)

New **Render test** tab, read-only: renders each photo in the album `RAW-merger Render Test` from each source
(Apple's RAW engine via `CIRAWFilter`; the camera's own JPEG/HEIC, or the preview embedded in the RAW; Photos' render
with edits) as HEIC 60/75/90 and JPEG 80/92, then shows size, % of the RAW and PSNR against the uncompressed render,
plus side-by-side crops of the same region. `--render-samples` runs it headlessly on the conversion-probe samples.

First run on 7 samples (Panasonic RW2 ~19.5 MB each):

| Apple RAW render | Size | % of RAW | PSNR |
|---|---|---|---|
| HEIC 60 | 0.8-1.4 MB | 4-7% | 40-44 dB |
| HEIC 75 | 1.2-1.9 MB | 6-10% | 42-46 dB |
| HEIC 90 | 2.4-4.0 MB | 12-20% | 43-48 dB |
| JPEG 80 | 2.0-3.5 MB | 10-17% | 41-46 dB |
| JPEG 92 | 2.7-4.6 MB | 14-23% | 42-47 dB |

HEIC 75 is about the size of JPEG 80 halved at similar quality, and it is what iPhones and Photos use natively.
The embedded camera preview in RW2 files is only 1920x1440, so it is not a real alternative for RAW-only photos.

**How Photos shows a pair:** it displays and exports the camera JPEG/HEIC unless "Use RAW as Original" is set
(0 pairs here). Verified: Photos' own export of two pairs matched the camera file (48 dB), not a RAW render.

## Decision: conversion format (2026-11-29)

Viorel compared the variants in the Render test tab and chose **Apple's RAW render (`CIRAWFilter` defaults,
Display P3) saved as HEIC quality 90**, for pairs as well as RAW-only photos. HEIC 100 was rejected: about the same
size as the RAW. This is now the default (`Conversion.current` in `Lab.swift`); the old "keep camera JPEG + XMP tag"
path stays available as `.keepCameraJPEG`.

- New pixels mean a new file hash, so Photos cannot re-link the copy to its RAW (no XMP trick needed).
- EXIF (date, camera, lens), GPS and TIFF data are copied from the RAW; orientation is baked into the pixels.
- Dry run on the 7 samples (`--conversion-dryrun`, read-only): all rendered at full size, 0.6-5.3 MB each
  (Panasonic RW2: 2.4-4.0 MB vs 19.5 MB RAW and 6.7 MB camera JPEG), date, camera and GPS present.
- Edited photos are still skipped: Apple's RAW render ignores Photos edits.
