# 0005. Copies are Apple's RAW render, saved as HEIC quality 90

- **Status:** Superseded by 0009 · 2026-11-29
- **Area:** photos
- **Spec:** `docs/FINDINGS.md` (Render test, Decision)

## Context

The owner compared, in the Render test tab, Apple's RAW engine against the camera's own JPEG (pairs) and the camera
preview (RAW-only; only 1920×1440 on Panasonic), as HEIC 60/75/90/100 and JPEG 80/92. Apple's render matched Photos'
own export at 47–51 dB. HEIC 100 is about as big as the RAW.

## Decision

Every copy, for pairs and RAW-only photos alike, is the **Apple render** (`CIRAWFilter` defaults, Display P3) saved as
**HEIC quality 90**, with the RAW's EXIF, GPS and TIFF data, orientation baked in. About 2.4–4 MB for a 19.5 MB
Panasonic RAW.

## Rejected

| Option | Why not |
|---|---|
| Keep the camera JPEG for pairs | Owner preferred Apple's render |
| Camera preview for RAW-only | 1920×1440, a sixth of the pixels |
| HEIC 100 | 10–19 MB, almost the RAW's size |
| JPEG | Bigger for the same quality; HEIC is what Photos uses natively |

## Consequences

Converted pairs look different from what Photos showed (camera JPEG → Apple render); the review screen must say so.
New pixels mean a new file, so re-linking can't happen. The live space test was done with JPEG copies; the HEIC path
needs its own end-to-end test before the first real batch.
