# S9. Choose the quality and manage backups

- **Requirement:** Accepted · **Build:** Planned
- **Rests on:** 0009
- **Screens:** M12 Settings, from the gallery toolbar

**When** I care more about space or more about quality, **I want** to see what each quality level looks like and costs against the original, **so that** I choose well.

**Steps:** Settings → Quality → pick a photo (or a sample) → compare levels → choose.

## Acceptance criteria

1. Quality is a setting; the default is HEIC 90.
2. M12 shows each level (60, 75, 90, 100) as a crop of the same spot next to the original, with its size and its share of the RAW size.
3. The comparison uses one of the owner's own photos (default: a recent pair), and the spot can be moved.
4. A batch records the quality it was converted with; changing the setting doesn't change converted photos.
5. Settings also holds RAW backup: on (default) or off, and its folder.
6. Each run's backup is kept 10 days, then the app deletes it.
7. Settings lists the backups: run date, photo count, size, days left, and the total. Each has Delete now (asks first) and View, which opens a gallery of the backed-up photos with Show in Finder.