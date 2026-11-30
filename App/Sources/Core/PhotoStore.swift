import Foundation
import Photos
import AppKit
import UniformTypeIdentifiers

/// What the run needs from the Photos library. `PhotoKitStore` is the real one; the self-test and the screenshots
/// use an in-memory one, so they never touch the owner's library.
protocol PhotoStore: AnyObject {
    /// Whether the photo has a title, caption or keywords (copying them needs the Automation permission).
    func needsScriptMetadata(_ originalID: String) -> Bool
    /// Writes the original's RAW to `url` (downloading it from iCloud if needed).
    func exportRAW(of originalID: String, to url: URL) async throws
    /// Photos' rendered edit of an edited photo, full size, copied to `url`.
    func exportRenderedEdit(of originalID: String, to url: URL) async throws
    /// Adds the copy to Photos with the original's date, place, favourite, hidden flag and albums, and to the
    /// converted album. Returns the copy's id.
    func createCopy(of originalID: String, file: URL, filename: String) async throws -> String
    /// The same for several copies in one change to the library, which is much faster than one at a time. Returns
    /// the copies' ids in order.
    func createCopies(_ requests: [CopyRequest]) async throws -> [String]
    /// A copy of this original made by an earlier, interrupted attempt, if Photos has one.
    func findCopy(of originalID: String, filename: String) -> String?
    /// Copies title, caption and keywords (Photos AppleScript).
    func copyScriptMetadata(from originalID: String, to copyID: String)
    /// The check (glossary): problems found with a copy, empty when it passes.
    func check(copyID: String, against originalID: String) -> [String]
    /// Asks to move photos to Recently Deleted. macOS shows its own confirmation; throws `PhotoStoreError.declined`
    /// when it is cancelled.
    func delete(_ ids: [String]) async throws
    func presence(of ids: [String]) -> [String: PrivatePhotos.Presence]
    /// Whether Photos re-linked a RAW to this copy.
    func hasRAW(_ id: String) -> Bool
    /// The photos in the keep album; nil when there is no keep album.
    func keptIDs() -> Set<String>?
    func createKeepAlbum() async throws
}

struct CopyRequest { let originalID: String; let file: URL; let filename: String }

extension PhotoStore {
    func createCopies(_ requests: [CopyRequest]) async throws -> [String] {
        var ids: [String] = []
        for r in requests { ids.append(try await createCopy(of: r.originalID, file: r.file, filename: r.filename)) }
        return ids
    }
}

enum PhotoStoreError: LocalizedError {
    case declined, missing, noPlaceholder, notRendered
    var errorDescription: String? {
        switch self {
        case .declined: return "Nothing was deleted."
        case .missing: return "The photo is no longer in the library"
        case .noPlaceholder: return "Photos didn't make the copy"
        case .notRendered: return "Photos didn't give a rendered edit"
        }
    }
}

/// "Converted by RAW Merger" (glossary: converted album).
enum ConvertedAlbum {
    static let title = "Converted by RAW Merger"

    static func find() -> PHAssetCollection? {
        let o = PHFetchOptions()
        o.predicate = NSPredicate(format: "title == %@", title)
        return PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: o).firstObject
    }
}

final class PhotoKitStore: PhotoStore {
    private func asset(_ id: String) -> PHAsset? {
        let o = PHFetchOptions(); o.includeHiddenAssets = true
        return PHAsset.fetchAssets(withLocalIdentifiers: [id], options: o).firstObject
    }

    func needsScriptMetadata(_ originalID: String) -> Bool {
        asset(originalID).map(PrivatePhotos.hasScriptMetadata) ?? false
    }

    func exportRAW(of originalID: String, to url: URL) async throws {
        guard let a = asset(originalID) else { throw PhotoStoreError.missing }
        let res = PHAssetResource.assetResources(for: a)
        guard let raw = res.first(where: { ResourceKinds.isImageOriginal($0) && ResourceKinds.isRAW($0) }) else { throw PhotoStoreError.missing }
        try? FileManager.default.removeItem(at: url)
        let o = PHAssetResourceRequestOptions(); o.isNetworkAccessAllowed = true
        try await PHAssetResourceManager.default().writeData(for: raw, toFile: url, options: o)
    }

    func exportRenderedEdit(of originalID: String, to url: URL) async throws {
        guard let a = asset(originalID) else { throw PhotoStoreError.missing }
        let src: URL? = await withCheckedContinuation { cont in
            let o = PHContentEditingInputRequestOptions(); o.isNetworkAccessAllowed = true
            a.requestContentEditingInput(with: o) { input, _ in cont.resume(returning: input?.fullSizeImageURL) }
        }
        // The content editing input of an edited photo is the rendered edit, never the RAW itself.
        guard let src, !ResourceKinds.isRAWFile(src) else { throw PhotoStoreError.notRendered }
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.copyItem(at: src, to: url)
    }

    func createCopy(of originalID: String, file: URL, filename: String) async throws -> String {
        guard let original = asset(originalID) else { throw PhotoStoreError.missing }
        let albums = PHAssetCollection.fetchAssetCollectionsContaining(original, with: .album, options: nil)
        let converted = ConvertedAlbum.find()
        var newID: String?
        try await PHPhotoLibrary.shared().performChanges {
            let req = PHAssetCreationRequest.forAsset()
            let opts = PHAssetResourceCreationOptions()
            opts.originalFilename = filename
            req.addResource(with: .photo, fileURL: file, options: opts)
            req.creationDate = original.creationDate
            req.location = original.location
            req.isFavorite = original.isFavorite
            req.isHidden = original.isHidden
            guard let ph = req.placeholderForCreatedAsset else { return }
            newID = ph.localIdentifier
            albums.enumerateObjects { col, _, _ in
                if col.canPerform(.addContent) { PHAssetCollectionChangeRequest(for: col)?.addAssets([ph] as NSArray) }
            }
            let albumReq = converted.flatMap { PHAssetCollectionChangeRequest(for: $0) }
                ?? PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: ConvertedAlbum.title)
            albumReq.addAssets([ph] as NSArray)
        }
        guard let newID else { throw PhotoStoreError.noPlaceholder }
        return newID
    }

    func createCopies(_ requests: [CopyRequest]) async throws -> [String] {
        if requests.count == 1 { return [try await createCopy(of: requests[0].originalID, file: requests[0].file, filename: requests[0].filename)] }
        var originals: [PHAsset] = []
        for r in requests {
            guard let a = asset(r.originalID) else { throw PhotoStoreError.missing }
            originals.append(a)
        }
        let albums = originals.map { PHAssetCollection.fetchAssetCollectionsContaining($0, with: .album, options: nil) }
        let converted = ConvertedAlbum.find()
        var newIDs: [String?] = Array(repeating: nil, count: requests.count)
        try await PHPhotoLibrary.shared().performChanges {
            var byAlbum: [String: (PHAssetCollection, [PHObjectPlaceholder])] = [:]
            var all: [PHObjectPlaceholder] = []
            for (i, r) in requests.enumerated() {
                let original = originals[i]
                let req = PHAssetCreationRequest.forAsset()
                let opts = PHAssetResourceCreationOptions()
                opts.originalFilename = r.filename
                req.addResource(with: .photo, fileURL: r.file, options: opts)
                req.creationDate = original.creationDate
                req.location = original.location
                req.isFavorite = original.isFavorite
                req.isHidden = original.isHidden
                guard let ph = req.placeholderForCreatedAsset else { continue }
                newIDs[i] = ph.localIdentifier
                all.append(ph)
                albums[i].enumerateObjects { col, _, _ in
                    guard col.canPerform(.addContent) else { return }
                    byAlbum[col.localIdentifier, default: (col, [])].1.append(ph)
                }
            }
            for (col, phs) in byAlbum.values { PHAssetCollectionChangeRequest(for: col)?.addAssets(phs as NSArray) }
            let albumReq = converted.flatMap { PHAssetCollectionChangeRequest(for: $0) }
                ?? PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: ConvertedAlbum.title)
            albumReq.addAssets(all as NSArray)
        }
        guard !newIDs.contains(where: { $0 == nil }) else { throw PhotoStoreError.noPlaceholder }
        return newIDs.map { $0! }
    }

    func findCopy(of originalID: String, filename: String) -> String? {
        guard let original = asset(originalID), let album = ConvertedAlbum.find() else { return nil }
        let o = PHFetchOptions(); o.includeHiddenAssets = true
        var found: String?
        PHAsset.fetchAssets(in: album, options: o).enumerateObjects { a, _, stop in
            guard let d = a.creationDate, let od = original.creationDate, abs(d.timeIntervalSince(od)) < 1 else { return }
            if PHAssetResource.assetResources(for: a).contains(where: { $0.originalFilename == filename }) {
                found = a.localIdentifier; stop.pointee = true
            }
        }
        return found
    }

    func copyScriptMetadata(from originalID: String, to copyID: String) {
        ScriptMetadata.copy(from: originalID, to: copyID)
    }

    func check(copyID: String, against originalID: String) -> [String] {
        guard let copy = asset(copyID) else { return ["The copy is missing"] }
        guard let original = asset(originalID) else { return ["The original is missing"] }
        var problems: [String] = []
        if PHAssetResource.assetResources(for: copy).contains(where: ResourceKinds.isRAW) { problems.append("The RAW came back on the copy") }
        if let a = copy.creationDate, let b = original.creationDate, abs(a.timeIntervalSince(b)) > 1 { problems.append("Different date") }
        if (copy.creationDate == nil) != (original.creationDate == nil) { problems.append("Different date") }
        if copy.isFavorite != original.isFavorite { problems.append("Different favourite") }
        let copyAlbums = Self.albumIDs(copy)
        let wanted = Self.albumIDs(original, addableOnly: true)
        if !wanted.isSubset(of: copyAlbums) { problems.append("Not in all of the original's albums") }
        if let c = ConvertedAlbum.find(), !copyAlbums.contains(c.localIdentifier) { problems.append("Not in “\(ConvertedAlbum.title)”") }
        return problems
    }

    private static func albumIDs(_ a: PHAsset, addableOnly: Bool = false) -> Set<String> {
        var ids = Set<String>()
        PHAssetCollection.fetchAssetCollectionsContaining(a, with: .album, options: nil).enumerateObjects { c, _, _ in
            if !addableOnly || c.canPerform(.addContent) { ids.insert(c.localIdentifier) }
        }
        return ids
    }

    func delete(_ ids: [String]) async throws {
        let o = PHFetchOptions(); o.includeHiddenAssets = true
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: o)
        guard assets.count > 0 else { return }
        do {
            try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(assets) }
        } catch let e as NSError where e.domain == PHPhotosErrorDomain && e.code == PHPhotosError.userCancelled.rawValue {
            throw PhotoStoreError.declined
        } catch let e as NSError where e.domain == "PHPhotosErrorDomain" && e.code == 3072 {
            throw PhotoStoreError.declined
        }
    }

    func presence(of ids: [String]) -> [String: PrivatePhotos.Presence] { PrivatePhotos.presence(of: ids) }

    func keptIDs() -> Set<String>? {
        let albums = KeepAlbum.find()
        guard !albums.isEmpty else { return nil }
        let o = PHFetchOptions(); o.includeHiddenAssets = true
        var ids = Set<String>()
        for a in albums { PHAsset.fetchAssets(in: a, options: o).enumerateObjects { p, _, _ in ids.insert(p.localIdentifier) } }
        return ids
    }

    func createKeepAlbum() async throws { try await KeepAlbum.create() }

    func hasRAW(_ id: String) -> Bool {
        asset(id).map { PHAssetResource.assetResources(for: $0).contains(where: ResourceKinds.isRAW) } ?? false
    }
}

extension ResourceKinds {
    static func isRAWFile(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .rawImage) ?? false
    }
}

