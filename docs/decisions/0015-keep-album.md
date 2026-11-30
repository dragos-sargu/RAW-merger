# 0015. Photos in an album called RAW keep their RAW

- **Status:** Accepted · 2026-11-30 (PR #31, merged as #33)
- **Area:** product, safety, design

## Context

The glossary has **Keep RAW**, your mark on a photo so it's never offered for conversion. No screen lets you make that
mark. Today the only protection is not selecting the photo, and you have to remember that every time. A month's Select
makes it easy to forget.

## Decision

1. **The mark is an album.** Photos in an album named RAW keep their RAW. Capitals and spaces around the name don't
   matter. If several albums have that name, all of them count. Shared albums never do.
2. **The app asks for it.** On the first launch without the album, a sheet explains it and offers Create album "RAW" or
   Not now. Once the album exists, the sheet says how to fill it in Photos.
3. **It asks again at Convert** while the album is missing or empty. "Convert without keeping any" stops that for good.
4. **Kept photos are greyed out** in the gallery, with a "Kept" label. No kind of selection can pick them.
5. **The album is read when it matters:** when a run starts, before each photo, right before originals are deleted, and
   before "Delete N again". A photo that joins during a run counts as skipped, and its original stays. If its copy was
   already made, the copy stays too, like other skipped photos (#15).

## Rejected

| Option | Why not |
|---|---|
| A mark stored by the app | Doesn't follow you to other devices, and is gone if the app's data is |
| A keyword | Needs the Automation permission (0011) |
| Favourites | People already use them for something else |
| Hiding kept photos | You can't see that the mark worked |
| Any album, chosen in Settings | Settings holds only Quality (0011 item 5). A fixed name needs no setting |

## Consequences

Renaming or deleting the album ends the protection, with no warning beyond the sheet coming back. An album is needed: a
Photos folder called RAW does nothing. Someone who has an album called RAW for another reason will see its photos kept.

Adds a sheet to M3 and criteria to S2, S4, S6 and S7.

## Conflict check

- 0004: none. The app still converts and deletes only what you pick.
- 0006: none. Shared Library photos stay out of the gallery.
- 0011 item 1, "nothing on screen that isn't needed": the sheet and the "Kept" label are extra. The sheet comes up once at
  launch, and at Convert only until the album has photos or you decline.
- 0011 item 2 and S2 #6, "Convert starts at once": conflicts until the album has photos or you decline. Needs your call.
- Numbers 0013 and 0014 are taken by open PRs, so this is 0015.
