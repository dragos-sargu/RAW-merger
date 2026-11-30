import Foundation
import Photos

/// The few undocumented PhotoKit properties the app relies on (see docs/RISKS.md). Each one is looked up by name and
/// answers `nil` when this macOS doesn't have it, so callers can fall back to the safe choice instead of guessing.
enum PrivatePhotos {
    private static func has(_ object: NSObject, _ key: String) -> Bool { object.responds(to: NSSelectorFromString(key)) }

    /// Whether a photo is in the iCloud Shared Library (0006). `nil`: this macOS doesn't say.
    static func isInSharedLibrary(_ a: PHAsset) -> Bool? {
        guard has(a, "participatesInLibraryScope") else { return nil }
        return (a.value(forKey: "participatesInLibraryScope") as? NSNumber)?.boolValue ?? false
    }

    /// Whether a photo has a title, caption or keywords, which only Photos' AppleScript can copy. Asking avoids the
    /// Automation permission on runs that don't need it (0010 item 7). When unsure, says yes.
    static func hasScriptMetadata(_ a: PHAsset) -> Bool {
        guard has(a, "title"), has(a, "hasKeywords"), has(a, "assetDescriptionWasSet") else { return true }
        let title = (a.value(forKey: "title") as? String) ?? ""
        let keywords = (a.value(forKey: "hasKeywords") as? NSNumber)?.boolValue ?? false
        let caption = (a.value(forKey: "assetDescriptionWasSet") as? NSNumber)?.boolValue ?? false
        return !title.isEmpty || keywords || caption
    }

    /// Where an original is now.
    enum Presence: String, Codable { case inLibrary, recentlyDeleted, gone, goneOrRecentlyDeleted }

    /// Looks photos up including Recently Deleted, when this macOS allows it. Without the private option a photo in
    /// Recently Deleted can't be told apart from one deleted for good (`goneOrRecentlyDeleted`).
    static func presence(of ids: [String]) -> [String: Presence] {
        guard !ids.isEmpty else { return [:] }
        let o = PHFetchOptions()
        o.includeHiddenAssets = true
        let canSeeTrash = has(o, "includeTrashedAssets")
        if canSeeTrash { o.setValue(true, forKey: "includeTrashedAssets") }
        var found: [String: Presence] = [:]
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: o).enumerateObjects { a, _, _ in
            let trashed = has(a, "trashed") ? ((a.value(forKey: "trashed") as? NSNumber)?.boolValue ?? false) : false
            found[a.localIdentifier] = trashed ? .recentlyDeleted : .inLibrary
        }
        var out: [String: Presence] = [:]
        for id in ids { out[id] = found[id] ?? (canSeeTrash ? .gone : .goneOrRecentlyDeleted) }
        return out
    }

    /// `fileSize` of a resource, via KVC.
    static func size(_ r: PHAssetResource) -> Int64? { (r.value(forKey: "fileSize") as? NSNumber)?.int64Value }
}
