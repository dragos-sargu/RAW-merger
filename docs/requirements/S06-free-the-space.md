# S6. Remove the originals and free the space

- **Requirement:** Proposed · **Build:** Planned
- **Rests on:** 0003, 0004
- **Screens:** M8 Remove originals, M9 Free the space

**When** the copies are checked, **I want** to remove the originals and get the space back, **so that** my iCloud storage actually drops.

**Steps:** M7 → Remove N originals → macOS confirms → M9 guides emptying Recently Deleted in Photos → done.

## Acceptance criteria

1. Remove moves only originals whose copy passed; macOS asks for confirmation first.
2. After removing, the app says plainly that no space is freed until the items are deleted from Recently Deleted.
3. M9 shows how many items to delete and their dates, and opens Photos; the owner deletes them there.
4. The step ticks itself off when the originals are gone from Recently Deleted, or the owner confirms by hand if the app can't see it.
5. The app never empties Recently Deleted itself.
