# S3. Know what will happen before converting

- **Requirement:** Proposed · **Build:** Planned
- **Rests on:** 0004, 0005
- **Screens:** M5 Review batch

**When** I've picked photos, **I want** to see the saving and every way the result will differ, **so that** nothing surprises me later.

**Steps:** Review batch on M3 → M5 → Convert (or Back).

## Acceptance criteria

1. M5 shows the photo count, RAW freed, HEIC added (estimated) and the net saving.
2. It lists, each with its photos: pairs whose look will change (camera JPEG → Apple render), photos in albums, photos with a title, caption or keywords, and photos only in iCloud that must be downloaded (with the download size).
3. It names the format (Apple render, HEIC 90) and states that nothing is deleted at this step.
4. Convert is disabled for an empty batch or above the batch limit.
