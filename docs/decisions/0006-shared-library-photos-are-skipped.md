# 0006. Shared Library photos are skipped

- **Status:** Accepted · 2026-11-30 (PR #12)
- **Area:** photos, safety

## Context

The owner uses iCloud Shared Library: 55 pairs (1.0 GB of RAW) are in it. PhotoKit creates new photos in the personal
library and can't move them into the Shared Library. Removing a Shared Library original removes it for every
participant. Shared Library storage counts against the person who created it.

## Decision

Photos in the Shared Library are excluded from conversion and shown greyed out with the reason.

## Rejected

| Option | Why not |
|---|---|
| Convert and leave the copy in the personal library | Other participants lose the photo |
| Convert, then ask the owner to "Move to Shared Library" by hand | Possible later; error-prone at batch size |

## Consequences

Relies on a private PhotoKit flag; if it disappears the app must skip conversion rather than guess.

## Conflict check

0003, 0004: none.
