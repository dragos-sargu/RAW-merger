# S5. Check the copies

- **Requirement:** Accepted (0011) · **Build:** Works
- **Rests on:** 0004, 0011, 0014
- **Screens:** M6 Progress

**When** the copies are made, **I want** proof they are right before anything is deleted, **so that** I never lose a photo.

**Steps:** M6 Convert done → Check runs by itself → Delete originals.

## Acceptance criteria

1. Each copy is checked: present, no RAW attached, same date (±1 s), favourite and albums as its original.
2. Each copy is checked when it's made, and all copies again right after the last one is made, with no wait (0014, Provisional).
3. Only originals whose copy passed both checks are offered for deletion; the rest are counted as skipped with their originals kept.
