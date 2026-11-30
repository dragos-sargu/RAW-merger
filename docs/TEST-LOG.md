# Keep-JPEG test log

Batch: album "RAW-merger Test", 265 pairs (2021-08 to 2025-02). 11 edited pairs are skipped, so 254 are processed.
RAW bytes in the processed pairs: 3.54 GB.

| When (UTC) | Step | iCloud Photos usage |
|---|---|---|
| 2026-11-29 11:44 | Baseline, before anything | 645.7 GB |
| 2026-11-29 11:44 | Step 1: 254 JPEG-only copies via PhotoKit, identical bytes | see below |

**Result of step 1 (verified):** within minutes, every one of the 254 copies had the RAW re-attached
(`.photo` + `.alternatePhoto`), with the original filename. 18 already had it at creation time.

**Probe, 2026-11-29 ~12:00 UTC** (one pair per variant, checked after 60 s):

| Variant | Bytes | Filename | RAW re-attached? |
|---|---|---|---|
| name | identical | renamed (`RM_`) | **yes**, and the filename was reverted to the original |
| bytes | +1 XMP tag, lossless | same | no |
| both | +1 XMP tag, lossless | renamed | no |

Conclusion: Photos links a new asset to an existing one by **file content (hash/fingerprint)**, not by name.
A lossless metadata change is enough to break the link. Still to confirm after iCloud sync.

| When (UTC) | Step | Result |
|---|---|---|
| 2026-11-29 ~12:00 | Cleanup: deleted the 254 identical-byte copies (incl. "name" probe) | all 253 checked originals still have their RAW |
| 2026-11-29 ~12:05 | Step 1 redo: 252 copies with lossless XMP tag (+2 kept probe copies) = 254 | 254 JPEG-only, 0.83 GB |
| 2026-11-29 ~12:12 | Re-check after 5 min | 0 of 254 got the RAW back |

Expected after step 2 + emptying those items from Recently Deleted: about 645.7 + 0.83 - 4.37 ≈ 642.2 GB (a drop of ~3.5 GB).
| 2026-11-29 13:40 | Step 2: Viorel deleted the 254 originals and emptied them from Recently Deleted | |
| 2026-11-29 13:42 | iCloud Photos usage | **642.4 GB** (was 645.7 GB, down 3.3 GB; expected ~3.5 GB) |
| 2026-11-29 13:45 | Per-photo verify | 254/254 copies present, JPEG-only, same date and favorite, in test album; originals no longer in library |
| 2026-11-30 14:13 | One-day re-check (`--lab-verify`, read-only) | 252/254 copies present, JPEG-only, same date and favorite. 0 RAWs came back. The other 2 (IMG_6789, IMG_6790) are no longer under the copy's ID, but a single-file HEIC with the same capture time exists for each (1.9 and 2.2 MB, vs 4.0 and 4.5 MB for the tagged copies), so they were replaced, not re-paired. No original is back in the library. |
