# RAW Merger

A Mac app that frees iCloud Photos space by dropping the RAW half of RAW+JPEG pairs you don't plan to edit.

Status: proof of concept. See [docs/FINDINGS.md](docs/FINDINGS.md) for what we know about how iCloud handles pairs.

## Build

```bash
xcodegen generate
xcodebuild -project RAWMerger.xcodeproj -scheme RAWMerger -derivedDataPath build -allowProvisioningUpdates build
open build/Build/Products/Debug/RAWMerger.app --args --scan --out "$PWD/reports"
```

## Tabs

- **Inventory** (read-only): counts RAW+JPEG pairs and the space the RAW halves use. Writes
  `inventory-summary.json` and `inventory-pairs.csv`.
- **Test lab**: the keep-JPEG experiment. It only touches photos in an album named `RAW-merger Test`.
