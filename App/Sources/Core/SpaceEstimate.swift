import Foundation

/// The numbers on the selection bar (S2 #5): the space a run frees, and the space it needs on the way.
enum SpaceEstimate {
    /// Most photos a run may hold (0011 item 2).
    static let maxPerRun = 500

    /// HEIC bytes per pixel of the Apple render at each quality: medians of the seven render-test samples
    /// (reports/render-lab, 2026-11-29). An estimate; a run reports the real sizes.
    static func bytesPerPixel(quality: Int) -> Double {
        switch quality {
        case ..<68: return 0.08
        case ..<83: return 0.11
        case ..<95: return 0.22
        default: return 0.9
        }
    }

    static func copyBytes(_ item: LibraryItem, quality: Int) -> Int64 {
        Int64(Double(item.pixelWidth * item.pixelHeight) * bytesPerPixel(quality: quality))
    }

    struct Summary: Equatable {
        var count = 0
        /// The originals' size minus the copies' size: what's freed once Recently Deleted is emptied.
        var freed: Int64 = 0
        /// The copies, which use iCloud next to the originals until Recently Deleted is emptied.
        var iCloudNeeded: Int64 = 0
        /// The copies in the library on this Mac, plus room to download and back up a couple of RAWs at a time.
        var macNeeded: Int64 = 0
    }

    static func summary(_ items: [LibraryItem], quality: Int) -> Summary {
        var s = Summary()
        var largestRAW: Int64 = 0
        for i in items {
            let copy = copyBytes(i, quality: quality)
            s.count += 1
            s.freed += i.originalBytes - copy
            s.iCloudNeeded += copy
            s.macNeeded += copy
            largestRAW = max(largestRAW, i.rawBytes)
        }
        if s.count > 0 { s.macNeeded += 3 * largestRAW + 100_000_000 }
        return s
    }

    /// Free space on the startup disk for things the user asked for.
    static func macFreeBytes() -> Int64? {
        let url = URL(fileURLWithPath: NSHomeDirectory())
        let v = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return v?.volumeAvailableCapacityForImportantUsage
    }
}

extension Int64 {
    /// "6.9 GB", in the style Finder uses.
    var bytesText: String { ByteCountFormatter.string(fromByteCount: self, countStyle: .file) }
}
