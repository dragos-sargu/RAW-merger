# S5. Check the copies

- **Requirement:** Proposed · **Build:** Planned
- **Rests on:** 0004
- **Screens:** M7 Check

**When** a batch is converted, **I want** proof each copy is right before anything is removed, **so that** I never lose a photo.

**Steps:** M6 done → M7 (runs at once, then again after a short wait) → Remove originals.

## Acceptance criteria

1. Each copy is checked: present, no RAW attached, same date (±1 s), favourite and albums as its original.
2. The check runs right after converting and again after 5 minutes (re-linking was seen within minutes in the PoC).
3. M7 shows "N copies OK, M failed"; only originals whose copy passed both checks can be removed.
4. A side-by-side of 6 random copies and their originals is shown.
