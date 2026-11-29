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
