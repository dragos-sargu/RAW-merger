# 0009. Copies are Apple's RAW render as HEIC; the quality is a setting, 90 by default

- **Status:** Accepted · 2026-11-30 (PR #12)
- **Area:** photos, design
- **Supersedes:** 0005

## Context

0005 fixed the quality at HEIC 90. In the PRD review the owner asked for a quality setting, 90 by default, with a
visual comparison against the original so the choice is easy to make well.

## Decision

- Every copy is the **Apple render** (`CIRAWFilter` defaults, Display P3), saved as **HEIC**, with the RAW's EXIF, GPS
  and TIFF data and orientation baked in. (Unchanged from 0005.)
- **Quality is a setting** in Settings (M12): 60, 75, **90 (default)**, 100. The setting shows each level as a crop of
  the same spot of one of the owner's photos next to the original, with its file size and share of the RAW.
- A batch records the quality it used; changing the setting never touches converted photos.

## Rejected

| Option | Why not |
|---|---|
| Fixed HEIC 90 (0005) | Owner wants the choice |
| A free slider 0–100 | Hard to compare; four levels cover the useful range |
| JPEG as an option | Bigger for the same quality; HEIC is Photos' native format |

## Consequences

S9 (Choose the quality) and M12. Everything else 0005 said still holds.

## Conflict check

0005 superseded. S3, S4 updated to "the chosen quality".
