import Foundation
import Photos

/// The keep album (glossary): an album named "RAW" that the owner makes and fills. Photos in it keep their RAW: they
/// are not shown, converted or deleted.
enum KeepAlbum {
    static let title = "RAW"

    static func matches(_ name: String?) -> Bool {
        name?.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare(title) == .orderedSame
    }

    /// Every regular album with that name; never a shared album.
    static func find() -> [PHAssetCollection] {
        var out: [PHAssetCollection] = []
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil).enumerateObjects { c, _, _ in
            if matches(c.localizedTitle) { out.append(c) }
        }
        return out
    }

    static func create() async throws {
        try await PHPhotoLibrary.shared().performChanges {
            _ = PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle: title)
        }
    }
}
