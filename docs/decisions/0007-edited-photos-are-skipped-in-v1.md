# 0007. Edited photos are skipped in the first version

- **Status:** Superseded by 0011 · 2026-11-30
- **Area:** photos

## Context

55 pairs carry Photos edits. The Apple render ignores edits; Photos' edited render can be read, but converting with
it bakes the edit in for good.

## Decision

Edited photos are excluded from the first version and shown greyed out with the reason. Baking the edit in is a later
option.

## Rejected

| Option | Why not |
|---|---|
| Use the Apple render and drop the edit | Loses work the owner did |
| Bake the edit in now | Irreversible; needs its own review screen |

## Conflict check

0005: an edited copy would not be the plain Apple render; that's why it is a separate later decision.
