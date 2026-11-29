import Foundation
import Photos
import CoreLocation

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
                let newID = try await makeJPEGOnlyCopy(pair)
                var entry = LabLogEntry(originalID: pair.id, newID: newID, rawFilename: pair.raw.originalFilename,
                                        rawBytes: ResourceInfo.size(pair.raw) ?? 0, jpegBytes: ResourceInfo.size(pair.jpeg) ?? 0,
                                        createdAt: Date())
                if let new = PHAsset.fetchAssets(withLocalIdentifiers: [newID], options: nil).firstObject {
                    entry.newAssetResourceTypes = PHAssetResource.assetResources(for: new).map { "\($0.type.rawValue):\($0.uniformTypeIdentifier)" }
                }
                upsert(entry)
                status = "Created JPEG-only copy of \(pair.jpeg.originalFilename)"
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

    private func makeJPEGOnlyCopy(_ pair: LabPair) async throws -> String {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .appendingPathComponent(pair.jpeg.originalFilename)
        try FileManager.default.createDirectory(at: tmp.deletingLastPathComponent(), withIntermediateDirectories: true)
        let ro = PHAssetResourceRequestOptions(); ro.isNetworkAccessAllowed = true
        try await PHAssetResourceManager.default().writeData(for: pair.jpeg, toFile: tmp, options: ro)

        let original = pair.asset
        let albums = PHAssetCollection.fetchAssetCollectionsContaining(original, with: .album, options: nil)
        var newID: String?
        try await PHPhotoLibrary.shared().performChanges {
            let req = PHAssetCreationRequest.forAsset()
            let opts = PHAssetResourceCreationOptions()
            opts.originalFilename = pair.jpeg.originalFilename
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

    /// Writes what is in the test album, with each item's resources, for inspection.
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
