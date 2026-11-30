# RAW Merger: handoff

Written 2026-11-29 at the end of the proof of concept, when the project moved to a spec-driven setup
(decision [0001](decisions/0001-decisions-live-in-the-repo.md)). Read this first, then `CLAUDE.md`,
`docs/product/vision.md`, `docs/glossary.md` and `docs/decisions/README.md`. Where this file and a decision disagree,
the decision wins.

## 1. What this is

A personal Mac app that frees iCloud Photos space by replacing RAW+JPEG pairs (and RAW-only photos) the owner picks
with a single HEIC photo, then removing the originals. Apple has no way to drop only the RAW half, and a friend's
export-delete-reimport attempt failed.

### The owner and constraints

- One user, a photographer. Mac with Xcode 27.2, macOS 27.2, Photos with iCloud Photos (about 646 GB), an iCloud
  Shared Library, and many shared albums. Cameras: Panasonic (RW2) and iPhone (ProRAW DNG, RAW+HEIC).
- Timezone UTC+2. Builds are signed with the owner's Apple Development team (`project.yml`).

## 2. Status at a glance

| Area | State |
|---|---|
| Read-only inventory of pairs and RAW-only photos | Built (PoC Inventory tab) |
| Drop the RAW (copy, check, remove, empty Recently Deleted) | **Proven live** on 254 pairs: 645.7 → 642.4 GB ([TEST-LOG.md](TEST-LOG.md)) |
| Why Photos re-links copies | Found: identical file content. Any change to the bytes avoids it ([FINDINGS.md](FINDINGS.md)) |
| Metadata and albums | Date, location, favourite, hidden, albums: built and checked. Titles/captions/keywords via AppleScript: built, not yet run on a real copy |
| Shared albums / Shared Library | Shared albums unaffected. 55 pairs in the Shared Library: to be skipped ([0006](decisions/0006-shared-library-photos-are-skipped.md)) |
| Conversion format | Decided: Apple render, HEIC, quality setting 90 by default ([0009](decisions/0009-apple-render-quality-is-a-setting.md)). Dry run only |
| Full app | Built (0011): Gallery, Progress, Settings, banner, next-day check. Self-test passes against an in-memory library; first live run on a sample batch the owner picks is issue #1 |

Open checks: an end-to-end run of the HEIC path, named faces on converted photos, the next-day re-check of the
test batch. All are GitHub issues.

## 3. Repository

| Path | What |
|---|---|
| `App/Sources/Core/` | The app's logic: `LibraryIndex` (photos with a RAW), `Selection`, `SpaceEstimate`, `Journal`, `Renderer` (Apple render to tagged HEIC), `PhotoStore` (everything that touches Photos), `RunEngine` (one run, Convert to Done), `NextDayCheck`, `AppModel` |
| `App/Sources/UI/` | Screens (`GalleryView`, `RunView`, `SettingsView`), the floating glass layer, `AppSelfTest` (`--app-selftest`), `TestLab` (Window ▸ Test Lab: manual scenarios on the test album, plus the PoC tabs), `Screenshots` (`--screenshots`), `FakePhotoStore` (in-memory library for both) |
| `App/Sources/PoC/` | PoC SwiftUI app, opened with `--poc` or any PoC launch argument: `Inventory.swift` (scan), `PairBrowser.swift`, `Lab.swift` (test album flow, `Conversion`), `Phase2.swift` (metadata, album and conversion probes, `ScriptMetadata`), `LibraryScope.swift` (Shared Library flag), `RenderLab.swift` (Render test tab), `RAWMergerApp.swift` (tabs, launch arguments) |
| `project.yml` | XcodeGen project |
| `docs/` | Vision, glossary, decisions, requirements, screens, flows, research |
| `reports/` | Gitignored output of scans and probes |

## 4. Architecture (PoC; the app will move the logic into a tested package)

- PhotoKit for reading, creating and deleting photos; `PHAssetResourceManager` to export the RAW and JPEG.
- `CIRAWFilter` (defaults, Display P3) renders the RAW; ImageIO writes HEIC 90 with the RAW's EXIF/GPS/TIFF.
- `PHAssetCreationRequest` makes the copy with date, location, favourite, hidden; albums via
  `PHAssetCollectionChangeRequest`; title, caption, keywords via Photos AppleScript (`id` = `localIdentifier`).
- Private APIs used (see RISKS.md): `fileSize` on `PHAssetResource`, the Recently Deleted smart album subtype,
  `participatesInLibraryScope` on `PHAsset`.

## 5. Workflow

The loop: idea → conflict check → grilling (`grilling` skill) → design critique
(`design:design-critique`) → Proposed decision in a PR → owner merges → build in a separate PR. See `CLAUDE.md`.

## 6. Build and run

See `CLAUDE.md` → Building and testing.
