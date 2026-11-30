import Foundation
import Photos
import CoreLocation
import ImageIO
import CoreImage

/// Step 2 experiment: replace a RAW+JPEG pair with a JPEG-only copy.
/// Safety: only touches assets inside the album named `LabModel.albumName`.
struct LabLogEntry: Codable, Identifiable {
    var id: String { originalID }
    let originalID: String
    var newID: String?
    let rawFilename: String
    let rawBytes: Int64
    let jpegBytes: Int64
    var createdAt: Date?
    var originalDeletedAt: Date?
    var newAssetResourceTypes: [String] = []
    var note: String?
}

struct LabPair: Identifiable {
    let asset: PHAsset
    let raw: PHAssetResource
    let jpeg: PHAssetResource
    let hasEdits: Bool
    var id: String { asset.localIdentifier }
}

@MainActor
final class LabModel: ObservableObject {
    static let albumName = "RAW-merger Test"

    @Published var album: PHAssetCollection?
    @Published var testPairs: [LabPair] = []
    @Published var jpegOnly: [PHAsset] = []
    @Published var log: [LabLogEntry] = []
    @Published var status = ""
    @Published var busy = false

    let logURL: URL

    init(outputDir: URL) {
        logURL = outputDir.appendingPathComponent("lab-log.json")
        if let data = try? Data(contentsOf: logURL) {
            let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
            log = (try? dec.decode([LabLogEntry].self, from: data)) ?? []
        }
    }

    func refresh() {
        let opts = PHFetchOptions()
        opts.predicate = NSPredicate(format: "title == %@", Self.albumName)
        album = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: opts).firstObject
        testPairs = []; jpegOnly = []
        guard let album else { status = "Create an album named “\(Self.albumName)” in Photos and add test pairs to it."; return }
        PHAsset.fetchAssets(in: album, options: nil).enumerateObjects { a, _, _ in
            let res = PHAssetResource.assetResources(for: a)
            let originals = res.filter(ResourceInfo.isImageOriginal)
            if let raw = originals.first(where: ResourceInfo.isRAW), let jpeg = originals.first(where: { !ResourceInfo.isRAW($0) }) {
                let edits = res.contains { $0.type == .adjustmentData || $0.type == .fullSizePhoto }
                self.testPairs.append(LabPair(asset: a, raw: raw, jpeg: jpeg, hasEdits: edits))
            } else {
                self.jpegOnly.append(a)
            }
        }
        status = "\(testPairs.count) test pairs, \(jpegOnly.count) JPEG-only items in “\(Self.albumName)”."
    }

    /// Phase A: create the JPEG-only copy next to the original. Nothing is deleted.
    func createJPEGCopies() async {
        busy = true; defer { busy = false; refresh() }
        for pair in testPairs where !pair.hasEdits && !log.contains(where: { $0.originalID == pair.id && $0.newID != nil }) {
            do {
                let newID = try await makeJPEGOnlyCopy(pair, changeBytes: true)
                var entry = LabLogEntry(originalID: pair.id, newID: newID, rawFilename: pair.raw.originalFilename,
                                        rawBytes: ResourceInfo.size(pair.raw) ?? 0, jpegBytes: ResourceInfo.size(pair.jpeg) ?? 0,
                                        createdAt: Date())
                if let new = PHAsset.fetchAssets(withLocalIdentifiers: [newID], options: nil).firstObject {
                    entry.newAssetResourceTypes = PHAssetResource.assetResources(for: new).map { "\($0.type.rawValue):\($0.uniformTypeIdentifier)" }
                }
                upsert(entry)
                status = "Created single-photo copy of \(pair.jpeg.originalFilename)"
            } catch {
                status = "Failed on \(pair.jpeg.originalFilename): \(error.localizedDescription)"
            }
        }
    }

    /// Phase B: delete the originals whose copy exists. macOS shows its own confirmation dialog.
    /// Deleted items go to Recently Deleted and still use iCloud space until that album is emptied in Photos.
    func deleteOriginals() async {
        busy = true; defer { busy = false; refresh() }
        let ids = log.filter { $0.newID != nil && $0.originalDeletedAt == nil }.map(\.originalID)
        let inAlbum = Set(testPairs.map(\.id))
        let targets = ids.filter { inAlbum.contains($0) }   // never delete outside the test album
        guard !targets.isEmpty else { status = "Nothing to delete."; return }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: targets, options: nil)
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(assets) }
            let now = Date()
            for id in targets { if let i = log.firstIndex(where: { $0.originalID == id }) { log[i].originalDeletedAt = now } }
            saveLog()
            status = "Moved \(targets.count) originals to Recently Deleted."
        } catch {
            status = "Delete cancelled or failed: \(error.localizedDescription)"
        }
    }

    private func makeJPEGOnlyCopy(_ pair: LabPair, changeBytes: Bool = false, changeName: Bool = false) async throws -> String {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let name: String
        let tmp: URL
        switch Conversion.current {
        case .appleRAWHEIC(let quality):
            // Decided 2026-11-29: Apple's RAW render, HEIC. New pixels, so the hash is new by construction.
            name = (pair.raw.originalFilename as NSString).deletingPathExtension + ".HEIC"
            tmp = dir.appendingPathComponent(name)
            try await Conversion.renderRAW(pair.raw, quality: quality, workDir: dir, to: tmp)
        case .keepCameraJPEG:
            let exported = dir.appendingPathComponent("export-" + pair.jpeg.originalFilename)
            let ro = PHAssetResourceRequestOptions(); ro.isNetworkAccessAllowed = true
            try await PHAssetResourceManager.default().writeData(for: pair.jpeg, toFile: exported, options: ro)
            name = changeName ? "RM_" + pair.jpeg.originalFilename : pair.jpeg.originalFilename
            tmp = dir.appendingPathComponent(name)
            if changeBytes { try Self.rewriteWithNewHash(exported, to: tmp) } else { try FileManager.default.moveItem(at: exported, to: tmp) }
        }

        let original = pair.asset
        let albums = PHAssetCollection.fetchAssetCollectionsContaining(original, with: .album, options: nil)
        var newID: String?
        try await PHPhotoLibrary.shared().performChanges {
            let req = PHAssetCreationRequest.forAsset()
            let opts = PHAssetResourceCreationOptions()
            opts.originalFilename = name
            opts.shouldMoveFile = true
            req.addResource(with: .photo, fileURL: tmp, options: opts)
            req.creationDate = original.creationDate
            req.location = original.location
            req.isFavorite = original.isFavorite
            req.isHidden = original.isHidden
            if let ph = req.placeholderForCreatedAsset {
                newID = ph.localIdentifier
                albums.enumerateObjects { col, _, _ in
                    if col.canPerform(.addContent) { PHAssetCollectionChangeRequest(for: col)?.addAssets([ph] as NSArray) }
                }
            }
        }
        guard let newID else { throw NSError(domain: "Lab", code: 1, userInfo: [NSLocalizedDescriptionKey: "No placeholder"]) }
        ScriptMetadata.copy(from: original.localIdentifier, to: newID)   // title, caption, keywords (no PhotoKit API)
        return newID
    }

    /// Removes every item from the test album. Photos stay in the library.
    func clearAlbum() async {
        refresh()
        guard let album else { return }
        let assets = PHAsset.fetchAssets(in: album, options: nil)
        let n = assets.count
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCollectionChangeRequest(for: album)?.removeAssets(assets)
            }
            refresh()
            status = "Removed \(n) items from “\(Self.albumName)”. They are still in your library."
        } catch { status = "Could not clear album: \(error.localizedDescription)" }
    }

    /// Adds assets to the test album, creating it if needed. Only changes album membership.
    func addToAlbum(_ ids: [String]) async {
        busy = true; defer { busy = false; refresh() }
        refresh()
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        do {
            let existing = album
            try await PHPhotoLibrary.shared().performChanges {
                let req = existing.flatMap { PHAssetCollectionChangeRequest(for: $0) }
                    ?? PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: Self.albumName)
                req.addAssets(assets)
            }
            status = "Added \(assets.count) pairs to “\(Self.albumName)”."
        } catch { status = "Could not add to album: \(error.localizedDescription)" }
    }

    /// Cleanup after the first, failed round: deletes copies that got their RAW re-attached.
    /// Only deletes assets this app created (IDs from lab-log.json / probe-log.json) that are now pairs.
    /// `limit` lets us delete one first and check that its original is intact.
    func deleteRepairedCopies(limit: Int?) async -> String {
        let dir = logURL.deletingLastPathComponent()
        struct Probe: Codable { let variant: String; let originalID: String; let newID: String }
        let probes = (try? JSONDecoder().decode([Probe].self, from: Data(contentsOf: dir.appendingPathComponent("probe-log.json")))) ?? []
        var candidates = log.compactMap { e in e.newID.map { (orig: e.originalID, copy: $0) } }
        candidates += probes.map { (orig: $0.originalID, copy: $0.newID) }
        // Keep only copies that are now pairs, i.e. Photos re-attached the RAW.
        let repaired = candidates.filter { c in
            guard let a = PHAsset.fetchAssets(withLocalIdentifiers: [c.copy], options: nil).firstObject else { return false }
            return PHAssetResource.assetResources(for: a).contains { $0.type == .alternatePhoto && ResourceInfo.isRAW($0) }
        }
        let batch = limit.map { Array(repaired.prefix($0)) } ?? repaired
        guard !batch.isEmpty else { return "nothing to delete" }
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: batch.map(\.copy), options: nil)
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(assets) }
        } catch { return "delete failed: \(error.localizedDescription)" }
        let deleted = Set(batch.map(\.copy))
        for i in log.indices where log[i].newID.map(deleted.contains) == true {
            log[i].newID = nil; log[i].createdAt = nil; log[i].newAssetResourceTypes = []
            log[i].note = "first copy had identical bytes, RAW re-attached, deleted"
        }
        // Record the good probe copies so the redo skips their originals.
        for p in probes where !deleted.contains(p.newID) && !log.contains(where: { $0.originalID == p.originalID && $0.newID != nil }) {
            if let i = log.firstIndex(where: { $0.originalID == p.originalID }) {
                log[i].newID = p.newID; log[i].createdAt = Date(); log[i].note = "probe copy (\(p.variant)), kept"
            }
        }
        saveLog()
        // Check the originals still hold their RAW.
        let originals = PHAsset.fetchAssets(withLocalIdentifiers: batch.map(\.orig), options: nil)
        var intact = 0
        originals.enumerateObjects { a, _, _ in
            if PHAssetResource.assetResources(for: a).contains(where: ResourceInfo.isRAW) { intact += 1 }
        }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let result = "deleted \(batch.count) copies; originals found \(originals.count), with RAW intact \(intact)"
        try? result.write(to: dir.appendingPathComponent("delete-result.txt"), atomically: true, encoding: .utf8)
        return result
    }

    /// Probe: which change stops Photos from re-attaching the RAW to a JPEG-only copy?
    /// Variant "bytes": metadata tag added losslessly (new file hash), same filename.
    /// Variant "name": identical bytes, different filename.
    /// Variant "both": new hash and new filename.
    /// Only adds photos, never deletes. Results go to probe-log.json.
    func runProbe() async {
        refresh()
        struct ProbeResult: Codable { let variant: String; let originalID: String; let newID: String; let resourcesAtCreate: [String]; var resourcesLater: [String] = [] }
        var results: [ProbeResult] = []
        let originals = Set(log.map(\.originalID))
        let candidates = testPairs.filter { !$0.hasEdits && originals.contains($0.id) }.prefix(3)
        for (pair, variant) in zip(candidates, ["bytes", "name", "both"]) {
            do {
                let id = try await makeJPEGOnlyCopy(pair, changeBytes: variant != "name", changeName: variant != "bytes")
                let a = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
                results.append(ProbeResult(variant: variant, originalID: pair.id, newID: id, resourcesAtCreate: a.map(Self.describe) ?? []))
            } catch { status = "Probe \(variant) failed: \(error.localizedDescription)" }
        }
        try? await Task.sleep(for: .seconds(60))
        for i in results.indices {
            if let a = PHAsset.fetchAssets(withLocalIdentifiers: [results[i].newID], options: nil).firstObject {
                results[i].resourcesLater = Self.describe(a)
            }
        }
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? enc.encode(results).write(to: logURL.deletingLastPathComponent().appendingPathComponent("probe-log.json"))
        status = "Probe done."
    }

    /// Changes the file's hash without touching its pixels. A JPEG gets a comment right after its start marker and
    /// every other byte stays. Other formats get an XMP tag, which makes ImageIO rewrite the metadata: on a Fujifilm
    /// JPEG that dropped the maker notes (film simulation, focus mode).
    nonisolated static func rewriteWithNewHash(_ src: URL, to dst: URL) throws {
        let data = try Data(contentsOf: src)
        if data.starts(with: [0xFF, 0xD8]) {
            let text = Data("\(Renderer.creatorTool) \(UUID().uuidString)".utf8)
            let length = UInt16(text.count + 2)
            var out = Data([0xFF, 0xD8, 0xFF, 0xFE, UInt8(length >> 8), UInt8(length & 0xFF)])
            out.append(text)
            out.append(data.dropFirst(2))
            try out.write(to: dst, options: .atomic)
            return
        }
        guard let source = CGImageSourceCreateWithURL(src as CFURL, nil),
              let type = CGImageSourceGetType(source),
              let dest = CGImageDestinationCreateWithURL(dst as CFURL, type, 1, nil) else {
            throw NSError(domain: "Lab", code: 2, userInfo: [NSLocalizedDescriptionKey: "Cannot open image"])
        }
        let meta = CGImageMetadataCreateMutable()
        CGImageMetadataSetValueWithPath(meta, nil, "xmp:CreatorTool" as CFString, "RAW-merger" as CFString)
        let opts: [CFString: Any] = [kCGImageDestinationMetadata: meta, kCGImageDestinationMergeMetadata: true]
        var err: Unmanaged<CFError>?
        guard CGImageDestinationCopyImageSource(dest, source, opts as CFDictionary, &err) else {
            throw err?.takeRetainedValue() ?? NSError(domain: "Lab", code: 3)
        }
    }

    /// Writes what is in the test album, with each item's resources, for inspection.
    struct VerifyRow: Codable, Identifiable {
        var id: String { originalID }
        let originalID: String
        let rawFilename: String
        let originalState: String      // "in library", "in Recently Deleted", "not found (deleted or purged)"
        let originalHasRAW: Bool?
        let copyFound: Bool
        let copyJPEGOnly: Bool
        let dateMatches: Bool?
        let favoriteMatches: Bool?
        let copyInTestAlbum: Bool
        var ok: Bool { copyFound && copyJPEGOnly && dateMatches != false && copyInTestAlbum }
    }
    @Published var verifyRows: [VerifyRow] = []

    /// Per-photo check: is each JPEG copy there and JPEG-only, and where is its original now?
    func verify() -> String {
        refresh()
        // The expected date and favorite come from the inventory taken before the test.
        let dir = logURL.deletingLastPathComponent()
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let inv = (try? dec.decode([PairRecord].self, from: Data(contentsOf: dir.appendingPathComponent("inventory-pairs.json")))) ?? []
        let before = Dictionary(inv.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let inAlbum: Set<String> = {
            var ids = Set<String>()
            if let album { PHAsset.fetchAssets(in: album, options: nil).enumerateObjects { a, _, _ in ids.insert(a.localIdentifier) } }
            return ids
        }()
        // Recently Deleted is not public API; this undocumented smart album subtype works on some OS versions.
        var trashed = Set<String>()
        if let sub = PHAssetCollectionSubtype(rawValue: 1000000201),
           let rd = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: sub, options: nil).firstObject {
            PHAsset.fetchAssets(in: rd, options: nil).enumerateObjects { a, _, _ in trashed.insert(a.localIdentifier) }
        }
        var rows: [VerifyRow] = []
        for e in log where e.newID != nil {
            let orig = PHAsset.fetchAssets(withLocalIdentifiers: [e.originalID], options: nil).firstObject
            let copy = PHAsset.fetchAssets(withLocalIdentifiers: [e.newID!], options: nil).firstObject
            let copyRes = copy.map { PHAssetResource.assetResources(for: $0) } ?? []
            let state = trashed.contains(e.originalID) ? "in Recently Deleted"
                : orig != nil ? "in library" : "not found (deleted or purged)"
            let b = before[e.originalID]
            rows.append(VerifyRow(
                originalID: e.originalID, rawFilename: e.rawFilename, originalState: state,
                originalHasRAW: orig.map { PHAssetResource.assetResources(for: $0).contains(where: ResourceInfo.isRAW) },
                copyFound: copy != nil,
                copyJPEGOnly: copy != nil && !copyRes.contains(where: ResourceInfo.isRAW),
                dateMatches: b.flatMap { b in copy.map { abs(($0.creationDate ?? .distantPast).timeIntervalSince(b.creationDate ?? .distantFuture)) < 1 } },
                favoriteMatches: b.flatMap { b in copy.map { $0.isFavorite == b.isFavorite } },
                copyInTestAlbum: copy.map { inAlbum.contains($0.localIdentifier) } ?? false))
        }
        verifyRows = rows
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? enc.encode(rows).write(to: dir.appendingPathComponent("verify-report.json"))
        let ok = rows.filter(\.ok).count
        let states = Dictionary(grouping: rows, by: \.originalState).map { "\($0.value.count) \($0.key)" }.sorted().joined(separator: ", ")
        // For a missing copy, look for any photo taken at the same moment, in case it came back under another ID.
        var lookalikes: [String: [String]] = [:]
        for r in rows where !r.copyFound {
            guard let d = before[r.originalID]?.creationDate else { continue }
            let o = PHFetchOptions()
            o.includeHiddenAssets = true
            o.predicate = NSPredicate(format: "creationDate >= %@ AND creationDate <= %@", d.addingTimeInterval(-2) as NSDate, d.addingTimeInterval(2) as NSDate)
            var found: [String] = []
            PHAsset.fetchAssets(with: o).enumerateObjects { a, _, _ in found.append(a.localIdentifier + " " + Self.describe(a).joined(separator: " | ")) }
            lookalikes[r.rawFilename] = found
        }
        try? enc.encode(lookalikes).write(to: dir.appendingPathComponent("verify-missing-lookalikes.json"))
        let summary = "\(ok) of \(rows.count) copies OK (found, JPEG-only, same date, in test album). Originals: \(states). Recently Deleted readable: \(!trashed.isEmpty)"
        try? summary.write(to: dir.appendingPathComponent("verify-summary.txt"), atomically: true, encoding: .utf8)
        status = summary
        return summary
    }

    func writeStatus() {
        struct Item: Codable { let id: String; let created: Date?; let resources: [String]; let isPair: Bool; let hasEdits: Bool }
        var items: [Item] = []
        for p in testPairs {
            items.append(Item(id: p.id, created: p.asset.creationDate, resources: Self.describe(p.asset), isPair: true, hasEdits: p.hasEdits))
        }
        for a in jpegOnly {
            items.append(Item(id: a.localIdentifier, created: a.creationDate, resources: Self.describe(a), isPair: false, hasEdits: false))
        }
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]; enc.dateEncodingStrategy = .iso8601
        try? enc.encode(["status": status]).write(to: logURL.deletingLastPathComponent().appendingPathComponent("lab-status-msg.json"))
        try? enc.encode(items).write(to: logURL.deletingLastPathComponent().appendingPathComponent("lab-status.json"))
    }

    static func describe(_ a: PHAsset) -> [String] {
        PHAssetResource.assetResources(for: a).map {
            "type=\($0.type.rawValue) \($0.originalFilename) \($0.uniformTypeIdentifier) \(ResourceInfo.size($0) ?? -1)B"
        }
    }

    private func upsert(_ e: LabLogEntry) {
        if let i = log.firstIndex(where: { $0.originalID == e.originalID }) { log[i] = e } else { log.append(e) }
        saveLog()
    }

    private func saveLog() {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]; enc.dateEncodingStrategy = .iso8601
        try? FileManager.default.createDirectory(at: logURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? enc.encode(log).write(to: logURL)
    }
}


/// How a pair (or RAW-only photo) becomes a single lossy photo.
enum Conversion {
    case appleRAWHEIC(quality: Double)   // Apple's RAW engine (CIRAWFilter defaults), HEIC, RAW's EXIF/GPS copied
    case keepCameraJPEG                  // the pair's own camera JPEG, made unique with a lossless XMP tag

    /// Viorel's choice, 2026-11-29: Apple's RAW render at HEIC quality 90, for pairs and RAW-only photos.
    static var current: Conversion = .appleRAWHEIC(quality: 0.9)

    static func renderRAW(_ raw: PHAssetResource, quality: Double, workDir: URL, to out: URL) async throws {
        let rawURL = workDir.appendingPathComponent("raw-" + raw.originalFilename)
        try await Phase2.exportResource(raw, to: rawURL)
        try renderRAWFile(rawURL, quality: quality, to: out)
        try? FileManager.default.removeItem(at: rawURL)
    }

    static func renderRAWFile(_ rawURL: URL, quality: Double, to out: URL) throws {
        guard let f = CIRAWFilter(imageURL: rawURL), let img = f.outputImage,
              let cg = CIContext().createCGImage(img, from: img.extent, format: .RGBA8,
                                                 colorSpace: CGColorSpace(name: CGColorSpace.displayP3)) else {
            throw NSError(domain: "Conversion", code: 1, userInfo: [NSLocalizedDescriptionKey: "Core Image could not render this RAW"])
        }
        RenderLabModel.encode(cg, meta: RenderLabModel.props(rawURL), type: .heic, quality: quality, to: out)
        guard FileManager.default.fileExists(atPath: out.path) else {
            throw NSError(domain: "Conversion", code: 2, userInfo: [NSLocalizedDescriptionKey: "HEIC encode failed"])
        }
    }
}
