# S9. Choose the quality

- **Requirement:** Accepted · **Build:** Works
- **Rests on:** 0009, 0011
- **Screens:** M12 Settings (⌘,)

**When** I care more about space or more about quality, **I want** to see what each quality level looks like and costs against the original, **so that** I choose well.

**Steps:** Settings → Quality → pick a photo (or a sample) → compare levels → choose.

## Acceptance criteria

1. Quality is a setting; the default is HEIC 90.
2. M12 shows each level (60, 75, 90, 100) as a crop of the same spot next to the original, with its size and its share of the RAW size.
3. The comparison uses one of the owner's own photos (default: a recent pair), and the spot can be moved.
4. A batch records the quality it was converted with; changing the setting doesn't change converted photos.
5. Settings holds only Quality (0011 item 5). The RAW backup is automatic and per photo, with no setting (0011 item 5a).