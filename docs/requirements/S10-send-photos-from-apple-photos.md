# S10. Send photos from Apple Photos

- **Requirement:** Accepted (0013) · **Build:** Partly (built; test-album check is #24)
- **Rests on:** 0004, 0011, 0013
- **Screens:** Photos' Share menu → M3 Gallery

**When** I'm browsing in Apple Photos and see photos I won't edit, **I want** to send them to RAW Merger from there,
**so that** I don't have to find them again in another grid.

**Steps:** Photos ▸ select ▸ Share ▸ RAW Merger → M3 with them selected → Convert → M6.

## Acceptance criteria

1. Photos' Share menu lists RAW Merger (after it's turned on once in System Settings).
2. Sharing up to 500 photos opens RAW Merger on M3 with the matching photos selected, and the banner says
   "Selected N of M photos from Photos", plus how many couldn't be matched.
3. A shared photo matches the photo with a RAW taken within the same second; when several share that second, the file
   name decides; with no capture time, the file name alone, if unique. No match, or several, means not selected.
4. Nothing is converted or deleted until Convert is pressed.
5. If the library is still being read, the photos are matched again when it finishes.
