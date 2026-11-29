# Requirements

What the app must do, as the owner's stories. One file per story (S1…), each with the screens it passes through (IDs
from `docs/screens.md`), **testable acceptance criteria**, and the decisions it rests on. With the vision, this is the
PRD.

Each story has two statuses:

- **Requirement:** **Accepted** (agreed), **Provisional** (agreed for now), **Proposed** (in a PR, not agreed yet).
- **Build:** **Works** (built and meets every criterion), **Partly**, **Planned** (agreed, not built), **Gap** (no design yet).

The owner is the only user, at a Mac, with iCloud Photos on and a large library.

## Rules

- An acceptance criterion is something you can check: in a unit test, with a headless launch argument, in the app on
  the test album, or by reading the journal. Write numbers, not adjectives.
- Every story names the decisions it rests on. A criterion that no accepted decision supports is a new decision to
  propose first.
- A new story gets the next free number. A dropped story keeps its file with Requirement: Rejected.

## Index

| # | Story | Requirement | Build | Rests on |
|---|---|---|---|---|
| [S1](S01-see-what-raws-cost-me.md) | See what my RAWs cost me | Proposed | Planned | 0002, 0006, 0007 |
| [S2](S02-pick-photos-to-convert.md) | Pick the photos to convert | Proposed | Planned | 0004, 0005 |
| [S3](S03-know-what-will-happen.md) | Know what will happen before converting | Proposed | Planned | 0004, 0005 |
| [S4](S04-convert-a-batch.md) | Convert a batch | Proposed | Planned | 0003, 0004, 0005 |
| [S5](S05-check-the-copies.md) | Check the copies | Proposed | Planned | 0004 |
| [S6](S06-free-the-space.md) | Remove the originals and free the space | Proposed | Planned | 0003, 0004 |
| [S7](S07-make-sure-nothing-came-back.md) | Make sure nothing came back | Proposed | Planned | 0004 |
| [S8](S08-convert-raw-only-photos.md) | Convert RAW-only photos | Proposed | Planned | 0005 |

Drafted 2026-11-29 from `docs/ux-flows.md`, for the PRD review. Edited photos (0007) have no story yet: they are excluded.
