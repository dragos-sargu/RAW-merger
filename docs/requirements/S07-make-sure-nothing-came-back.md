# S7. Make sure nothing came back

- **Requirement:** Accepted (0011) · **Build:** Works
- **Rests on:** 0004, 0011
- **Screens:** M3 banner

**When** a run is done, **I want** to hear only if something went wrong later, **so that** I can trust it without checking.

**Steps:** automatic, the next day.

## Acceptance criteria

1. About 24 hours after a run, the app re-runs the S5 checks and confirms the originals are not back.
2. Nothing is shown when all is well. If something is wrong, a notification and the M3 banner say what and offer to fix it.
3. Proposed (0015): "Delete N again" leaves out photos in the keep album.
