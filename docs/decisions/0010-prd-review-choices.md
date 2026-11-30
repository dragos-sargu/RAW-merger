# 0010. First-version flow choices from the PRD review

- **Status:** Superseded by 0011 · 2026-11-30
- **Area:** product, design, safety
- **Spec:** `docs/ux-flows.md`, `docs/ux-flow-review.md`

## Context

Round 1 of the PRD grilling (issues #4–#11, design critique in `docs/ux-flow-review.md`).

## Decision

1. **RAW-only photos are in v1**, same flow as pairs (S8).
2. **Batch limit 500 photos**, lower when space is short.
3. **Space is shown honestly**: M5 shows iCloud usage now, after converting and after freeing; Convert is blocked when
   disk space can't hold the backup and downloads.
4. **Recently Deleted guidance**: the originals are the newest N items at the top; Delete All only when the app sees
   nothing else there.
5. **Undo**: after recovering originals in Photos within 30 days, the app deletes that batch's copies (macOS confirms).
6. **Wording**: "Delete originals", matching macOS's dialog (glossary).
7. **Automation permission** for titles, captions, keywords is asked only the first time a batch has any.
8. **Hidden photos are included**; their copies stay hidden.
9. **Quick picks** on M2 (older than 2 years, by year, biggest RAWs) open Browse with photos selected; they never convert directly.
10. From the critique: a batch's next step is always shown on M2; the "Removed" screen is folded into Free the space;
    notification permission is asked when the first batch finishes.

## Rejected

| Option | Why not |
|---|---|
| Pairs only in v1 | 150 GB of RAW-only photos is most of the saving |
| No batch limit | A failure or iCloud slowdown hits thousands of photos at once |
| "Remove originals" | Two words for one act once macOS's dialog says "delete" |

## Conflict check

0004, 0006, 0007, 0008, 0009: none.
