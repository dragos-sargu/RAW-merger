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
| [S1](S01-see-what-raws-cost-me.md) | See what my RAWs cost me | Rejected (0011) | — | 0011 |
| [S2](S02-pick-photos-to-convert.md) | Pick photos and convert them | Accepted | Partly (#8 planned) | 0004, 0006, 0011, 0012 |
| [S3](S03-know-what-will-happen.md) | Know what will happen before converting | Rejected (0011) | — | 0011 |
| [S4](S04-convert-a-batch.md) | Convert, and recover if it stops | Accepted | Partly (#10 planned) | 0003, 0004, 0008, 0009, 0011, 0012 |
| [S5](S05-check-the-copies.md) | Check the copies | Accepted | Works | 0004, 0011, 0014 |
| [S6](S06-free-the-space.md) | Delete the originals and free the space | Accepted | Works | 0003, 0004, 0011 |
| [S7](S07-make-sure-nothing-came-back.md) | Make sure nothing came back | Accepted | Works | 0004, 0011 |
| [S8](S08-convert-raw-only-photos.md) | Convert RAW-only photos | Accepted | Works | 0009 |
| [S9](S09-choose-the-quality.md) | Choose the quality | Accepted | Works | 0009, 0011 |
| [S10](S10-send-photos-from-apple-photos.md) | Send photos from Apple Photos | Accepted | Partly (#24) | 0004, 0011, 0013 |

Drafted 2026-11-29 from `docs/ux-flows.md`, for the PRD review. Accepted in the PRD review (PR #12, 2026-11-30). Edited photos (0007) have no story: they are excluded.

Redesign (0011, accepted 2026-11-30): gallery first, one run at a time. S1 and S3 rejected; S2, S4–S7 rewritten.

Built 2026-11-30 (the build PR implementing 0011): every accepted story is built and checked by `--app-selftest` against
an in-memory library. "Works" still needs the owner's first run on a sample batch the owner picks (issue #1). S9's criteria 5–7
(backup setting and list) contradicted 0011 items 5 and 5a and were replaced by one criterion that matches them.
