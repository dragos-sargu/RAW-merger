# Flow review, 2026-11-29

Design critique (`design:design-critique`) of the PRD draft: `docs/ux-flows.md`, `docs/screens.md`,
`docs/requirements/S1–S8`. Stage: early flows, no visuals, so this is about usability and structure, not looks.
Findings feed the grilling session; what is agreed becomes decisions and criteria in PR #12.

## Overall impression

The safety model is right and easy to explain: pick, convert, check, then delete yourself. The biggest risk is not
losing photos but **leaving batches half done**: the job is split over three moments with waits in between, and in the
middle your iCloud usage is *higher* than before.

## Usability

| # | Finding | Severity | Recommendation |
|---|---|---|---|
| U1 | Between Convert and Free the space, usage **goes up** (HEIC added, RAW still there). A nearly full iCloud could stop uploads mid-batch | 🔴 Critical | Show "now / after convert / after freeing" on M5. Warn when iCloud free space is below the HEIC to be added. Keep batches small enough |
| U2 | One batch needs the owner at 3–4 separate moments (convert, check after 5 min, delete, empty Recently Deleted). Easy to forget one; a batch with copies but no deleted originals wastes space | 🔴 Critical | A batch always shows its next step on M2 (banner) and in the Dock badge. Notify when the 5-minute check is done. Merge M8 into M9 so "Delete originals" leads straight to the guide |
| U3 | Emptying Recently Deleted by hand: hard to select exactly the right N items among others | 🔴 Critical | Originals are deleted in one go, so they are the newest N items at the top of Recently Deleted: say exactly that, with the first and last photo shown. "Delete All" only when the app can see nothing else is there |
| U4 | Undo is missing. Within 30 days the owner can recover originals in Photos, but then has duplicates | 🟡 Moderate | M11 offers "I recovered the originals: delete the copies", which deletes this batch's copies (after confirmation) |
| U5 | Look change for pairs is shown per photo (M4) but decided per batch | 🟡 Moderate | M5 shows a strip of 4–6 before/after samples from the batch |
| U6 | Download size: RAWs only in iCloud must be downloaded; 500 × 20 MB = 10 GB of local disk | 🟡 Moderate | M5 checks free disk space against the download size and blocks Convert with a clear message if short |
| U7 | M8 "Removed" is a dead-end screen with one button | 🟡 Moderate | Fold into M9 (see U2) |
| U8 | Next-day check needs notification permission, never asked for | 🟡 Moderate | Ask when the first batch finishes; also run the check on its own at launch when due |
| U9 | Browse has no "what's worth it" entry point; picking 3,000 photos by month is slow | 🟢 Minor | M2 shows ready-made picks: by year, "older than 2 years", "biggest RAWs". Still opens M3 with them selected, never converts directly |
| U10 | Re-scan after a batch: candidates already converted must disappear at once, not after a rescan | 🟢 Minor | The journal marks them; M3 hides them immediately |

## Hierarchy

- **M2 first look:** the saving number should dominate, with the next step for any unfinished batch above it.
- **M5:** net saving first, then warnings by impact (look change, metadata that can't be kept), then the format.
- **M7:** "N OK, M failed" as the headline; the sample side-by-side below.

## Consistency (copy)

| Element | Issue | Recommendation |
|---|---|---|
| "Remove originals" | macOS's own dialog says *delete*; two words for one act | Use **Delete originals** in the app and glossary |
| "Check" / "verify" | Code says verify, docs say check | Keep **Check** in the app, `verify` only in code (glossary lists it) |
| "Free the space" | Good: names the outcome, not the mechanism | Keep |

## Accessibility (Mac)

- Grid selection must work with the keyboard (arrows, shift, space) and VoiceOver must read "RAW, 19 MB, pair".
- Excluded photos must not rely on grey alone: show an icon and the reason.
- Before/After must be a labelled toggle, not a hover.

## What works well

- Nothing is deleted without a passed check, and the system dialog stays in the loop.
- The review screen collects every surprise in one place before any work starts.
- The next-day check closes the trust gap the PoC itself had.

## Priority recommendations

1. **Make the batch's next step impossible to miss** (U2, U7, U8): one banner, one notification, M8 folded into M9.
2. **Handle the temporary space increase** (U1, U6): show it, check iCloud and disk space, size batches to fit.
3. **Make emptying Recently Deleted precise** (U3) and add an undo path (U4).
