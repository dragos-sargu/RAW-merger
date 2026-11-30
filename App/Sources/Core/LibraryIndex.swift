import Foundation
import Photos
import UniformTypeIdentifiers
import AppKit

/// A photo the gallery can offer: a pair or a RAW-only photo (glossary). Read from PhotoKit, never changed.
struct LibraryItem: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case pair, rawOnly }

    let id: String                 // PHAsset.localIdentifier
    let date: Date?
    let modified: Date?
    let kind: Kind
    let rawFilename: String
    let rawBytes: Int64
    let lossyBytes: Int64          // the camera JPEG of a pair; 0 for a RAW-only photo
    let hasEdits: Bool
    let pixelWidth: Int
    let pixelHeight: Int
    var isShared: Bool?            // Shared Library (0006); nil when this macOS doesn't say

    /// Space the original takes: both halves of a pair.
    var originalBytes: Int64 { rawBytes + lossyBytes }
}

/// The photos of one calendar month, newest first.
struct MonthGroup: Identifiable, Equatable {
    let id: String                 // "2023-03", or "unknown"
    let title: String              // "March 2023"
    let items: [LibraryItem]
}

enum ResourceKinds {
    static func isRAW(_ r: PHAssetResource) -> Bool { UTType(r.uniformTypeIdentifier)?.conforms(to: .rawImage) ?? false }
    static func isImageOriginal(_ r: PHAssetResource) -> Bool { r.type == .photo || r.type == .alternatePhoto }
    static func isEdited(_ rs: [PHAssetResource]) -> Bool { rs.contains { $0.type == .adjustmentData || $0.type == .fullSizePhoto } }
}

/// Finds every photo with a RAW, keeps a cache on disk so a relaunch is quick, and rescans when the library changes.
/// Strictly read-only on the library.
@MainActor
final class LibraryIndex: NSObject, ObservableObject, PHPhotoLibraryChangeObserver {
    @Published private(set) var authStatus: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published private(set) var months: [MonthGroup] = []
    @Published private(set) var isScanning = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var hasScanned = false
    /// False when this macOS doesn't say which photos are in the Shared Library: converting is then off (0006).
    @Published private(set) var sharedLibraryKnown = true

    private(set) var byID: [String: LibraryItem] = [:]
    /// Gallery order, newest first; the index into this is what selection and the keyboard use.
    private(set) var ordered: [LibraryItem] = []

    /// True while the first scan fills an empty gallery: the gallery shows a small spinner instead of a loader.
    @Published private(set) var isFirstLoad = false
    /// How long the last scan took, for the scan-timing check.
    private(set) var lastScanSeconds: Double = 0

    /// Called before the gallery is rebuilt, so the keep album is read again.
    var onRebuild: () -> Void = {}

    private let cacheURL: URL
    private var cache = ScanCache()
    private var rescanTask: Task<Void, Never>?
    private var observing = false

    init(cacheURL: URL) {
        self.cacheURL = cacheURL
        super.init()
    }

    var isAuthorized: Bool { authStatus == .authorized || authStatus == .limited }

    func start() async {
        authStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard isAuthorized else { return }
        if ordered.isEmpty {
            cache = loadCache()
            apply(cache.items)
        }
        if !observing { PHPhotoLibrary.shared().register(self); observing = true }
        await scan()
    }

    func requestAccess() async {
        authStatus = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        if authStatus == .denied || authStatus == .restricted,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos") {
            NSWorkspace.shared.open(url)
        }
        await start()
    }

    func scan() async {
        guard isAuthorized, !isScanning else { return }
        isScanning = true
        progress = 0
        // With nothing on screen yet, photos show as they're found, newest first. Otherwise the gallery keeps what
        // it shows until the scan is done, so it never shrinks for a moment.
        isFirstLoad = ordered.isEmpty
        let firstLoad = isFirstLoad
        let t0 = Date()
        let cache = self.cache
        let onBatch: @Sendable ([LibraryItem], Double) -> Void = { [weak self] found, p in
            Task { @MainActor in
                guard let self, self.isScanning else { return }
                self.progress = p
                if firstLoad { self.apply(found) }
            }
        }
        let result = await Task.detached(priority: .userInitiated) { Self.runScan(cache: cache, onBatch: onBatch) }.value
        apply(result.items)
        self.cache = result
        saveCache(result)
        lastScanSeconds = Date().timeIntervalSince(t0)
        isScanning = false
        isFirstLoad = false
        hasScanned = true
    }

    /// For the screenshot and self-test modes: shows these items without touching Photos.
    func show(_ items: [LibraryItem], authorized: Bool = true) {
        authStatus = authorized ? .authorized : .notDetermined
        apply(items)
        hasScanned = true
    }

    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor in
            self.rescanTask?.cancel()
            self.rescanTask = Task {
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                await self.scan()
            }
        }
    }

    private func apply(_ items: [LibraryItem]) {
        sharedLibraryKnown = !items.contains { $0.isShared == nil }
        onRebuild()
        let visible = items.filter { $0.isShared != true }
            .sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        ordered = visible
        byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        months = Self.group(visible)
    }

    nonisolated static func group(_ items: [LibraryItem]) -> [MonthGroup] {
        let cal = Calendar.current
        let fmt = DateFormatter()
        fmt.setLocalizedDateFormatFromTemplate("MMMM yyyy")
        var groups: [MonthGroup] = []
        var current: [LibraryItem] = []
        var currentKey: String?
        var currentTitle = ""
        func flush() { if let k = currentKey, !current.isEmpty { groups.append(MonthGroup(id: k, title: currentTitle, items: current)) } }
        for item in items {
            let key: String
            let title: String
            if let d = item.date {
                let c = cal.dateComponents([.year, .month], from: d)
                key = String(format: "%04d-%02d", c.year ?? 0, c.month ?? 0)
                title = fmt.string(from: d)
            } else { key = "unknown"; title = "Unknown date" }
            if key != currentKey { flush(); current = []; currentKey = key; currentTitle = title }
            current.append(item)
        }
        flush()
        return groups
    }

    /// What the last scan found, kept on disk: the photos with a RAW, and the ones without, each with the date it
    /// was last changed, so a later scan only reads the resources of photos that changed.
    struct ScanCache: Codable, Sendable {
        var items: [LibraryItem] = []
        /// Photos without a RAW: id -> modification date (seconds since 1970; -1 when Photos has none).
        var withoutRAW: [String: Double] = [:]
    }

    /// Reads every image's resources, newest first, in batches, reusing the cache for photos that haven't
    /// changed, and keeps those with a RAW. Calls `onBatch` with everything found so far after each batch.
    nonisolated static func runScan(cache: ScanCache, onBatch: @escaping @Sendable ([LibraryItem], Double) -> Void) -> ScanCache {
        let opts = PHFetchOptions()
        opts.includeHiddenAssets = true
        opts.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let all = PHAsset.fetchAssets(with: opts)
        let cachedItems = Dictionary(cache.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out = ScanCache()
        let total = all.count
        // One thread: PhotoKit serialises resource lookups, and measured on the owner's library several threads were
        // 2.5 times slower (scan-timing, 2026-11-30). Batches of 1,000 keep the gallery filling as it goes.
        let workers = 1
        let chunk = 1000
        var start = 0
        while start < total {
            let end = min(start + chunk * workers, total)
            let assets = all.objects(at: IndexSet(integersIn: start..<end))
            let slices = stride(from: 0, to: assets.count, by: chunk).map { Array(assets[$0..<min($0 + chunk, assets.count)]) }
            let results = ScanSlices(count: slices.count)
            DispatchQueue.concurrentPerform(iterations: slices.count) { i in
                var f: [LibraryItem] = [], n: [(String, Double)] = []
                for asset in slices[i] {
                    let id = asset.localIdentifier
                    let mod = asset.modificationDate?.timeIntervalSince1970 ?? -1
                    let shared = PrivatePhotos.isInSharedLibrary(asset)
                    if var c = cachedItems[id], (c.modified?.timeIntervalSince1970 ?? -1) == mod {
                        c.isShared = shared
                        f.append(c)
                    } else if cache.withoutRAW[id] == mod {
                        n.append((id, mod))
                    } else if let item = makeItem(asset, shared: shared) {
                        f.append(item)
                    } else {
                        n.append((id, mod))
                    }
                }
                results.set(i, f, n)
            }
            for i in slices.indices {
                out.items += results.found[i]
                for (id, m) in results.plain[i] { out.withoutRAW[id] = m }
            }
            start = end
            onBatch(out.items, Double(start) / Double(max(total, 1)))
        }
        return out
    }

    nonisolated static func makeItem(_ asset: PHAsset, shared: Bool?) -> LibraryItem? {
        let res = PHAssetResource.assetResources(for: asset)
        let originals = res.filter(ResourceKinds.isImageOriginal)
        guard let raw = originals.first(where: ResourceKinds.isRAW) else { return nil }
        let lossy = originals.first { !ResourceKinds.isRAW($0) }
        return LibraryItem(
            id: asset.localIdentifier, date: asset.creationDate, modified: asset.modificationDate,
            kind: lossy == nil ? .rawOnly : .pair, rawFilename: raw.originalFilename,
            rawBytes: PrivatePhotos.size(raw) ?? 0, lossyBytes: lossy.flatMap(PrivatePhotos.size) ?? 0,
            hasEdits: ResourceKinds.isEdited(res), pixelWidth: asset.pixelWidth, pixelHeight: asset.pixelHeight,
            isShared: shared)
    }

    private func loadCache() -> ScanCache {
        guard let d = try? Data(contentsOf: cacheURL) else { return ScanCache() }
        // Dates as seconds, not ISO 8601: ISO drops the fractions, and the modification dates must match exactly.
        return (try? JSONDecoder().decode(ScanCache.self, from: d)) ?? ScanCache()
    }

    private func saveCache(_ c: ScanCache) {
        try? FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(c).write(to: cacheURL, options: .atomic)
    }
}

/// One batch's results, filled by several threads at once, one slot each.
private final class ScanSlices: @unchecked Sendable {
    private let lock = NSLock()
    private(set) var found: [[LibraryItem]]
    private(set) var plain: [[(String, Double)]]
    init(count: Int) { found = Array(repeating: [], count: count); plain = Array(repeating: [], count: count) }
    func set(_ i: Int, _ f: [LibraryItem], _ n: [(String, Double)]) { lock.lock(); found[i] = f; plain[i] = n; lock.unlock() }
}
