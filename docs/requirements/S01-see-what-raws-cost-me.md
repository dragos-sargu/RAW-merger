# S1. See what my RAWs cost me

- **Requirement:** Rejected by 0011 (proposed) · **Build:** Planned
- **Rests on:** 0002, 0006, 0007
- **Screens:** M1 Welcome, M2 Library

**When** my iCloud storage is filling up, **I want** to see how much space the RAW halves and RAW-only photos take, and which photos can't be converted, **so that** I know what's worth doing.

**Steps:** open the app → allow Photos access → the scan runs → M2 shows the saving and the breakdown.

## Acceptance criteria

1. The first launch explains in three lines what the app does and that it never deletes without asking; then macOS asks for full Photos access.
2. If access is denied or limited, M1 explains why full access is needed and opens System Settings; nothing else is shown.
3. The scan reads the library only; it changes nothing (no photo, album or setting).
4. M2 shows the possible saving first, then: pairs (count, RAW size), RAW-only photos (count, size), and excluded photos grouped by reason (edited, Shared Library, Keep RAW, already converted).
5. A 40,000-photo library scans in under 5 minutes, with progress; the result is cached and shown at once on the next launch, with the scan date and a Rescan button.
