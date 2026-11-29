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
