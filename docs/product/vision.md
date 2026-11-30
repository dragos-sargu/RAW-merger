# RAW Merger: vision

What the app is for, who it serves, and what it will not do. Short on purpose, and it rarely changes. Every decision in
`docs/decisions/` and every requirement in `docs/requirements/` must fit this page. Changing it is itself a decision.

Status: **Draft, 2026-11-29.** Written from the proof of concept and the owner's notes; the owner confirms or edits it
in review.

## The problem

Cameras and the iPhone can shoot RAW and JPEG at the same time. iCloud Photos keeps both halves as one photo, so the
RAW (about 20 MB each) eats storage long after anyone wants to edit it. Photos has no way to drop only the RAW half,
and the obvious workaround (export the JPEG, delete, re-import) fails: Photos recognises the identical file and brings
the RAW back, or frees nothing because of Recently Deleted. The library today: 2,911 pairs with about 57 GB of RAW,
plus 7,188 RAW-only photos (150 GB).

## What RAW Merger is

A personal Mac app that, for photos you pick, replaces the RAW+JPEG pair (or a RAW-only photo) with one HEIC photo
rendered by Apple's own RAW engine, keeps its metadata and albums, checks the result, and then lets you remove the
originals to actually free the space.

## Who it's for

One person: the owner, a photographer with a large iCloud Photos library who keeps recent RAWs for editing but is sure
about older ones. Uses a Mac with Photos and iCloud Photos turned on, and an iCloud Shared Library.

## Principles (in priority order)

1. **Never lose a photo.** Nothing is deleted that you did not pick, and no original is deleted before its copy is
   checked ([0004](../decisions/0004-never-delete-blindly.md)).
2. **You stay in control.** The app proposes; you choose the photos and confirm every delete in macOS's own dialog. No "convert everything".
3. **Keep everything Photos knows about the photo** that an app can keep: date, place, favourite, albums, titles and
   keywords. Say plainly what can't be kept ([RISKS.md](../RISKS.md)).
4. **Look as Photos would show it.** Conversion uses Apple's RAW rendering ([0009](../decisions/0009-apple-render-quality-is-a-setting.md)).
5. **Show the saving honestly.** Space is only freed after Recently Deleted is emptied; the app says so.

## In scope

- RAW+JPEG pairs and RAW-only photos in the system Photos library with iCloud Photos.
- Scanning, browsing, picking, converting, checking, guided removal, history, a next-day re-check.

## Out of scope (for now)

| Not doing | Why |
|---|---|
| Other users, App Store release | It's one person's tool, signed with the owner's developer team |
| Automatic rules ("convert everything older than X") | Principle 2 |
| Lightroom or folders on disk | Only Apple Photos holds the problem |
| Moving copies back into the Shared Library | No API ([0006](../decisions/0006-shared-library-photos-are-skipped.md)) |
| Editing photos | Photos does that |

## Open questions that may change this page

- Edited photos: convert with the edit baked in, or never? (decision 0007, Proposed)
