# S5. Check the copies

- **Requirement:** Proposed (0011) · **Build:** Planned
- **Rests on:** 0004, 0011
- **Screens:** M6 Progress

**When** the copies are made, **I want** proof they are right before anything is deleted, **so that** I never lose a photo.

**Steps:** M6 Convert done → Check runs by itself → Delete originals.

## Acceptance criteria

1. Each copy is checked: present, no RAW attached, same date (±1 s), favourite and albums as its original.
2. The check runs at once and again after 5 minutes; M6 shows a short wait.
3. Only originals whose copy passed both checks are offered for deletion; the rest are counted as skipped with their originals kept.
