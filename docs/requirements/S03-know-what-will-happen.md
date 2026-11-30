# S3. Know what will happen before converting

- **Requirement:** Rejected by 0011 (proposed) · **Build:** Planned
- **Rests on:** 0004, 0009, 0008, 0010
- **Screens:** M5 Review batch

**When** I've picked photos, **I want** to see the saving and every way the result will differ, **so that** nothing surprises me later.

**Steps:** Review batch on M3 → M5 → Convert (or Back).

## Acceptance criteria

1. M5 shows the photo count, RAW freed, HEIC added (estimated) and the net saving.
2. It lists, each with its photos: pairs whose look will change (camera JPEG → Apple render), photos in albums, photos with a title, caption or keywords, and photos only in iCloud that must be downloaded (with the download size).
3. It names the format (Apple render, HEIC at the chosen quality) and states that nothing is deleted at this step.
4. Convert is disabled for an empty batch or above the batch limit.
5. M5 shows iCloud usage now, after converting (higher: copies added, RAWs still there) and after freeing the space.
6. Convert is blocked, with the reason, when free disk space is below the RAW backup plus download size, or the batch is over 500 photos.
7. M5 shows 4–6 before/after samples from the batch.
8. M5 shows the RAW backup folder (on by default) and the space it needs.
