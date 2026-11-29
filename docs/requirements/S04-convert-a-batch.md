# S4. Convert a batch

- **Requirement:** Accepted · **Build:** Planned
- **Rests on:** 0003, 0004, 0009, 0008, 0010
- **Screens:** M6 Converting

**When** I've reviewed a batch, **I want** the copies made reliably, even if the Mac sleeps or the app quits, **so that** I can leave it running.

**Steps:** Convert on M5 → M6 → when done, Check copies.

## Acceptance criteria

1. Each copy is one HEIC (Apple render, at the chosen quality, 90 by default) with the RAW's date, camera, lens and GPS; it gets the original's date, location, favourite, hidden flag, albums, title, caption and keywords.
2. No copy is byte-identical to a file Photos already has.
3. M6 shows progress, photos done and time left; Pause and Resume work.
4. Quitting or a crash mid-batch, then reopening, resumes from the journal and never makes a second copy of a photo.
5. The Mac does not sleep while converting.
6. A photo that fails (download, render, save) is listed with the reason and its original is left alone.
7. No original is changed or removed during conversion.
8. Before a photo is converted, its RAW (and camera JPEG for a pair) is copied to the RAW backup folder, on by default; the folder is kept until the owner removes it.
9. After a power cut, crash or forced quit, the next launch shows the interrupted batch on M2 and offers **Resume** or **Roll back**.
10. Resume continues from the journal: photos already converted are not converted again; a copy that was half made is found and redone or removed.
11. Roll back deletes the copies this batch made (macOS confirms) and leaves every original as it was.
12. The journal is written to disk before and after each step of each photo, so its state survives a power cut.
13. Title, caption and keywords are copied through Photos' scripting; the Automation permission is asked only the first time a batch has any.
