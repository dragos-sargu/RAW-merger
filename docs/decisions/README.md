# Decisions

One file per decision (an ADR), from `0000-template.md`. Statuses: **Proposed** (in a PR), **Accepted** (the rule),
**Provisional** (the rule for now), **Superseded**, **Rejected**. Accepted decisions are never rewritten, only
superseded. See [0001](0001-decisions-live-in-the-repo.md).

| # | Decision | Status | Area |
|---|---|---|---|
| [0001](0001-decisions-live-in-the-repo.md) | Decisions live in the repo, merged by pull request | Accepted | process |
| [0002](0002-a-personal-mac-app-on-photokit.md) | A personal Mac app built on PhotoKit | Accepted | product, app |
| [0003](0003-replace-the-photo-to-drop-the-raw.md) | Drop the RAW by making a new photo and removing the original | Accepted | photos |
| [0004](0004-never-delete-blindly.md) | Never delete blindly: you pick, the copy is checked, you confirm | Accepted | safety |
| [0005](0005-apple-raw-render-as-heic-90.md) | Copies are Apple's RAW render, saved as HEIC quality 90 | Accepted | photos |
| [0006](0006-shared-library-photos-are-skipped.md) | Shared Library photos are skipped | Proposed | photos, safety |
| [0007](0007-edited-photos-are-skipped-in-v1.md) | Edited photos are skipped in the first version | Proposed | photos |

Backfilled 2026-11-29 from the proof of concept (`docs/FINDINGS.md`, `docs/TEST-LOG.md`). 0002 to 0005 record what
the owner already decided during the PoC; 0006 and 0007 are proposals for the PRD review.
