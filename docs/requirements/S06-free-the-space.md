# S6. Delete the originals and free the space

- **Requirement:** Proposed (0011) · **Build:** Planned
- **Rests on:** 0003, 0004, 0011
- **Screens:** M6 Progress

**When** the copies are checked, **I want** to delete the originals and get the space back, **so that** my iCloud usage drops.

**Steps:** M6 Delete originals… → macOS confirms → Empty Recently Deleted in Photos → Done.

## Acceptance criteria

1. The button says "Delete N originals…"; macOS asks first; only checked originals are included.
2. The next step says the space is freed only after they are deleted from Recently Deleted, that they are the newest N there, and has Open Photos.
3. The step ends with a confirm button, "I've deleted them". Pressing it checks the originals are gone; if any are still there it says how many. The step also completes by itself when the app sees them gone.
4. Done shows the space freed. The app never empties Recently Deleted itself.
