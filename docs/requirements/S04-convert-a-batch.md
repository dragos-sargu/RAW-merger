# S4. Convert a batch

- **Requirement:** Proposed · **Build:** Planned
- **Rests on:** 0003, 0004, 0005
- **Screens:** M6 Converting

**When** I've reviewed a batch, **I want** the copies made reliably, even if the Mac sleeps or the app quits, **so that** I can leave it running.

**Steps:** Convert on M5 → M6 → when done, Check copies.

## Acceptance criteria

1. Each copy is one HEIC (Apple render, quality 90) with the RAW's date, camera, lens and GPS; it gets the original's date, location, favourite, hidden flag, albums, title, caption and keywords.
2. No copy is byte-identical to a file Photos already has.
3. M6 shows progress, photos done and time left; Pause and Resume work.
4. Quitting or a crash mid-batch, then reopening, resumes from the journal and never makes a second copy of a photo.
5. The Mac does not sleep while converting.
6. A photo that fails (download, render, save) is listed with the reason and its original is left alone.
7. No original is changed or removed during conversion.
