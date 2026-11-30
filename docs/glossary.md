# Glossary

One meaning per word. Use these words in the app, the docs, the issues and the code comments. When a code name
differs, it's listed. Add a word here before using it in a decision.

| Word | Means | Not to be confused with / code name |
|---|---|---|
| **Photo** | One item in Photos, as you see it in the grid | `PHAsset` |
| **Pair** | A photo that holds both a RAW file and a JPEG (or HEIC) file from the camera. Photos shows the JPEG unless "Use RAW as Original" is set | `.photo` + `.alternatePhoto` resources |
| **RAW-only photo** | A photo with only a RAW file: shot RAW-only on the camera, or iPhone ProRAW | "RAW-only" in the inventory |
| **Camera JPEG** | The JPEG/HEIC half of a pair, as the camera made it | Not the **camera preview** |
| **Camera preview** | The small JPEG (1920×1440 on Panasonic) the camera hides inside a RAW file | Never offered as a conversion source |
| **Apple render** | The image Apple's RAW engine makes from the RAW with default settings, as Photos shows a RAW-only photo | `CIRAWFilter` |
| **Edited photo** | A photo with adjustments made in Photos (crop, light, filters). Its copy bakes the edit in | `adjustmentData` resource |
| **Original** | The photo as it is in your library before conversion: the pair or RAW-only photo | |
| **Copy** | The new photo RAW Merger makes from an original: one HEIC, no RAW | "JPEG-only copy" in the PoC code |
| **Convert** | Make the copy of an original, with its metadata and albums. Deletes nothing | |
| **Check** | Confirm a copy exists, holds no RAW, and has the original's date, place, favourite and albums | `verify` in code |
| **Re-link** | Photos recognising a file it has seen before and attaching the old RAW to it. The reason an untouched JPEG can't be reused | |
| **Delete originals** | Move originals whose copy passed its check to Recently Deleted. macOS asks first. Never "remove" | `deleteOriginals` |
| **RAW backup** | A temporary copy of a photo's RAW, made just before it is converted and deleted once its copy passes the check | |
| **Resume** / **Undo** | The two ways out of a run that didn't finish: continue from the journal, or delete the copies it made and leave originals as they were. Undo was called Roll back before 0011 | `RunEngine.resume`, `RunEngine.undo` |
| **Quality** | The HEIC quality level of copies: 60, 75, 90 (default), 100 | |
| **Recently Deleted** | Photos' album that keeps removed photos for 30 days. They still use iCloud space until you delete them from there | |
| **Free the space** | Delete the removed originals from Recently Deleted, in Photos. No app can do this step | |
| **Batch** | The photos you picked to convert together. Since 0011 the app calls one batch's trip from Convert to Done a **run** | |
| **Cancel** | Stop a run on the Progress screen and undo it: its copies are deleted (to Recently Deleted), originals stay, backups go (0012) | `RunEngine.cancel` |
| **Fetch** | Ask Photos to download a selected photo's original from iCloud before converting, in Photos' own storage (0012) | prefetch |
| **Share** | Photos ▸ Share ▸ RAW Merger: sends the photos selected in Photos to the gallery's selection (0013) | Share extension, `rawmerger://share` |
| **Run** | One conversion from Convert to Done: its photos, its quality and how far it got. One at a time (0011) | `RunJournal`, `RunEngine` |
| **Journal** | The app's record, on disk, of each photo in a run and how far it got | `RunJournal`, `run-journal.json`; `lab-log.json` in the PoC |
| **Next-day check** | Checking a batch again a day later, to be sure no RAW came back | |
| **Keep RAW** | Your mark on a photo so it's never converted or deleted. The mark is being in the **keep album** (0015, Proposed) | |
| **Keep album** | An album named RAW that you make. Its photos keep their RAW (0015, Proposed) | Not the **converted album**. `KeepAlbum` |
| **Shared Library** | iCloud Shared Library, a library several people add to and share. Its photos are skipped | `participatesInLibraryScope` (private) |
| **Shared album** | An iCloud shared album. Its photos are separate copies, so converting never touches them | `albumCloudShared` |
| **Album** | A regular album you made. A copy joins the same albums as its original | |
| **Converted album** | "Converted by RAW Merger": every copy joins it, so converted photos are easy to find | |
| **Saving** | RAW space freed minus HEIC space added, for a photo or a batch | |
