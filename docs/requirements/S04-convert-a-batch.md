# S4. Convert, and recover if it stops

- **Requirement:** Accepted (0011) · **Build:** Works
- **Rests on:** 0003, 0004, 0008, 0009, 0011, 0012
- **Screens:** M6 Progress, M3 banner

**When** I press Convert, **I want** the copies made safely even if the Mac shuts down, **so that** nothing is lost.

**Steps:** Convert → M6 Convert step → Check.

## Acceptance criteria

1. Each photo's RAW is copied to a temporary folder just before it is converted and deleted as soon as its copy passes the check; no more than a few photos are backed up at once.
2. An edited photo's copy is Photos' rendered edit, saved as HEIC at the chosen quality. Every other copy is one HEIC (Apple render, the quality from Settings, 90 by default) with the RAW's date, camera, lens and GPS, and the original's date, location, favourite, hidden flag, albums, title, caption and keywords.
3. Every copy joins the album "Converted by RAW Merger".
4. No copy is byte-identical to a file Photos already has. No original is changed during conversion.
5. M6 shows "N of M" and a bar; Pause works. The Mac does not sleep while converting.
6. A photo that fails is skipped and counted; its original is left alone.
7. The journal is written before and after every step of every photo.
8. If a run stops before Done (crash, power cut, quit, a step left undone), M3 shows a banner until it is resolved: "Last run didn't finish · N of M converted" with Resume and Undo….
9. Resume continues from the journal without converting anything twice. Undo deletes the copies the run made (macOS confirms; they go to Recently Deleted, and the banner says how many) and leaves the originals as they were; after originals were deleted, Undo first asks the owner to recover them in Photos.
10. While converting, checking, or before macOS's delete dialog was confirmed, M6 offers Cancel… next to Pause. It stops the run, deletes the copies made so far (macOS confirms; M6 says how many are now in Recently Deleted), leaves the originals as they were, and deletes the run's backups and journal. Cancelling macOS's dialog leaves the run paused with nothing deleted. Not offered once originals were deleted (0012).
11. Proposed (0015): a run never includes a photo in the keep album, and skips one that joins before its copy is made.
