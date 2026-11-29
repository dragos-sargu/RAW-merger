# 0004. Never delete blindly: you pick, the copy is checked, you confirm

- **Status:** Accepted · 2026-11-29
- **Area:** safety

## Context

The app removes photos from an irreplaceable library. The owner asked from the start that the user picks the batch and
that nothing is deleted blindly.

## Decision

1. Only photos the owner picked in the app are ever converted or removed. No "convert everything".
2. An original is removed only after its copy passed its check; a failed copy leaves its original untouched.
3. Removal goes through PhotoKit, so macOS asks for confirmation, and items go to Recently Deleted (30 days to undo).
4. Every step is written to a journal on disk, so a crash or quit resumes without second copies.
5. During development, tests touch only photos in a test album, and deletes are buttons the owner clicks.

## Rejected

| Option | Why not |
|---|---|
| Convert and delete in one step | One failure loses a photo |
| Empty Recently Deleted from the app | No API; and it is the last safety net |

## Consequences

Freeing space takes the owner's clicks at two points (remove, then empty Recently Deleted).
