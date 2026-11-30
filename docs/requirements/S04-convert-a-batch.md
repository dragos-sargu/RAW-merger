# S4. Convert, and recover if it stops

- **Requirement:** Proposed (0011) · **Build:** Planned
- **Rests on:** 0003, 0004, 0008, 0009, 0011
- **Screens:** M6 Progress, M3 banner

**When** I press Convert, **I want** the copies made safely even if the Mac shuts down, **so that** nothing is lost.

**Steps:** Convert → M6 Convert step → Check.

## Acceptance criteria

1. Each photo's RAW (and camera JPEG) is copied to the RAW backup folder before it is converted, when backup is on (default). The app deletes the run's backup once its copies passed the check and its originals are in Recently Deleted.
2. Each copy is one HEIC (Apple render, the quality from Settings, 90 by default) with the RAW's date, camera, lens and GPS, and the original's date, location, favourite, hidden flag, albums, title, caption and keywords.
3. No copy is byte-identical to a file Photos already has. No original is changed during conversion.
4. M6 shows "N of M" and a bar; Pause works. The Mac does not sleep while converting.
5. A photo that fails is skipped and counted; its original is left alone.
6. The journal is written before and after every step of every photo.
7. If a run stops before Done (crash, power cut, quit, a step left undone), M3 shows a banner until it is resolved: "Last run didn't finish · N of M converted" with Resume and Undo….
8. Resume continues from the journal without converting anything twice. Undo deletes the copies the run made (macOS confirms) and leaves the originals as they were; after originals were deleted, Undo first asks the owner to recover them in Photos.
