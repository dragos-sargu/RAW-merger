# S6. Delete the originals and free the space

- **Requirement:** Accepted (0011) · **Build:** Works
- **Rests on:** 0003, 0004, 0011
- **Screens:** M6 Progress

**When** the copies are checked, **I want** to delete the originals and get the space back, **so that** my iCloud usage drops.

**Steps:** M6 Check passes → macOS asks to delete the originals → Empty Recently Deleted in Photos → Done.

## Acceptance criteria

1. When every copy has passed, the app asks to delete the checked originals at once; macOS's dialog is the only confirmation. Only checked originals are included. If the dialog is cancelled, the step waits with a "Delete N originals" button.
2. The next step says the space is freed only after they are deleted from Recently Deleted, that they are the newest N there, and has Open Photos.
3. The step ends with a confirm button, "I've deleted them". Pressing it checks the originals are gone; if any are still there it says how many. The step also completes by itself when the app sees them gone.
4. Done shows the space freed. The app never empties Recently Deleted itself.
5. Proposed (0015): an original in the keep album is never included, even if it joined after its copy was made.
