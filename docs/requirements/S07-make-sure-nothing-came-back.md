# S7. Make sure nothing came back

- **Requirement:** Accepted · **Build:** Planned
- **Rests on:** 0004, 0010
- **Screens:** M10 History, M11 Batch

**When** a batch is finished, **I want** to know a day later that every copy is still RAW-free and every original is gone, **so that** I trust the saving.

**Steps:** Notification the next day → M11 → result.

## Acceptance criteria

1. A finished batch appears in History (M10) with date, photos, saving and failures.
2. About 24 hours after the space is freed, a notification offers the next-day check; it runs the S05 checks again and also confirms originals are not back.
3. Anything wrong is flagged on the batch, with the photos listed.
4. Undo: within 30 days, after the owner recovers the originals in Photos, M11 offers to delete this batch's copies (macOS confirms).
5. Notification permission is asked when the first batch finishes; if it is off, a due next-day check runs on its own at the next launch.
