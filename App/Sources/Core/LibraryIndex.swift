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

    private let cacheURL: URL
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
        if ordered.isEmpty { apply(loadCache()) }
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
        let cached = byID
        let report: @Sendable (Double) -> Void = { [weak self] p in Task { @MainActor in self?.progress = p } }
        let items = await Task.detached(priority: .userInitiated) { Self.runScan(cached: cached, progress: report) }.value
        apply(items)
        saveCache(items)
        isScanning = false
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

    /// Reads every image's resources (reusing the cache for photos that haven't changed) and keeps those with a RAW.
    nonisolated static func runScan(cached: [String: LibraryItem], progress: @escaping (Double) -> Void) -> [LibraryItem] {
        let opts = PHFetchOptions()
        opts.includeHiddenAssets = true
        opts.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
        let all = PHAsset.fetchAssets(with: opts)
        var out: [LibraryItem] = []
        all.enumerateObjects { asset, idx, _ in
            if idx % 500 == 0 { progress(Double(idx) / Double(max(all.count, 1))) }
            let shared = PrivatePhotos.isInSharedLibrary(asset)
            if var c = cached[asset.localIdentifier], c.modified == asset.modificationDate {
                c.isShared = shared
                out.append(c)
                return
            }
            if let item = makeItem(asset, shared: shared) { out.append(item) }
        }
        progress(1)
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

    private func loadCache() -> [LibraryItem] {
        guard let d = try? Data(contentsOf: cacheURL) else { return [] }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return (try? dec.decode([LibraryItem].self, from: d)) ?? []
    }

    private func saveCache(_ items: [LibraryItem]) {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        try? FileManager.default.createDirectory(at: cacheURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? enc.encode(items).write(to: cacheURL, options: .atomic)
    }
}
