# 0008. Batches survive a power cut: RAW backup on by default, resume or roll back

- **Status:** Accepted · 2026-11-30 (PR #12)
- **Area:** safety

## Context

In the PRD review the owner asked that nothing can be lost to a power cut or crash mid-batch, and that the app can
recover the process. The PoC wrote its journal only after each photo, and offered the RAW export as an option, off.

## Decision

1. **RAW backup, on by default.** Before converting a photo, the app copies its RAW (and a pair's camera JPEG) to a
   backup folder the owner chooses. It stays until the owner removes it. It can be turned off in Settings.
2. **Journal before and after every step** of every photo (backed up, converted, checked, original deleted), flushed
   to disk, so it is true after a power cut.
3. **On the next launch an interrupted batch is shown first**, with **Resume** (continue from the journal; a
   half-made copy is found and redone or removed; nothing is converted twice) or **Roll back** (delete the copies this
   batch made, macOS confirms; originals untouched).
4. After originals are deleted, rolling back is the undo path of [0010](0010-prd-review-choices.md): recover the
   originals in Photos, then the app deletes the copies.

## Rejected

| Option | Why not |
|---|---|
| Backup off by default | The owner wants a safety net outside iCloud |
| Silent automatic resume | The owner should see what happened and choose |

## Consequences

A batch needs local disk for the backup (about 20 MB per photo), checked on M5. Criteria in S3 and S4.

## Conflict check

0004 (journal, resume): extended, no conflict.
