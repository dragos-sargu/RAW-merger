# 0003. Drop the RAW by making a new photo and removing the original

- **Status:** Accepted · 2026-11-29
- **Area:** photos
- **Spec:** `docs/FINDINGS.md`, `docs/TEST-LOG.md`

## Context

PhotoKit can't remove one file from a photo. A byte-identical JPEG added back is **re-linked** to its RAW by Photos
within minutes, even renamed. Tested live on 254 pairs (2026-11-29): with a changed file the copy stayed RAW-free and,
after removing the originals and emptying Recently Deleted, iCloud usage fell from 645.7 to 642.4 GB.

## Decision

For each picked original: make a **copy** (a new photo, one file, never byte-identical to anything Photos has), carry
over its metadata and albums, **check** it, then **remove the original**. The owner frees the space by emptying those
items from Recently Deleted.

## Rejected

| Option | Why not |
|---|---|
| Re-import the camera JPEG unchanged | Re-linked to the RAW; nothing freed |
| Edit the photo (PhotoKit content editing) | Adds a rendered file, keeps every original: uses more space |
| Export and import through Photos' File > Import | Duplicate check offers to recover the original |

## Consequences

Some things can't be carried over (see `RISKS.md`): "date added", Memories, hand-named faces may need re-confirming.
