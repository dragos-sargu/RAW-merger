import Foundation
import Photos
import UniformTypeIdentifiers

/// One photo asset that holds both a RAW and a non-RAW (JPEG/HEIC) original.
struct PairRecord: Codable, Identifiable {
    let id: String              // PHAsset.localIdentifier
    let creationDate: Date?
    let isFavorite: Bool
    let rawIsOriginal: Bool     // user chose "Use RAW as Original"
    let rawFilename: String
    let rawUTI: String
    let rawBytes: Int64
    let jpegFilename: String
    let jpegUTI: String
    let jpegBytes: Int64
    let otherBytes: Int64       // edits, adjustment data, etc.
    let hasEdits: Bool
}

struct InventorySummary: Codable {
    var scannedAt = Date()
    var totalAssets = 0
    var imageAssets = 0
    var pairCount = 0
    var pairRawBytes: Int64 = 0
    var pairJpegBytes: Int64 = 0
    var pairsRawIsOriginal = 0
    var pairsWithEdits = 0
    /// Single-file RAWs (e.g. iPhone ProRAW DNG). Not pairs: deleting the RAW deletes the photo.
    var rawOnlyCount = 0
    var rawOnlyBytes: Int64 = 0
    /// Resources whose size PhotoKit didn't report.
    var unknownSizeResources = 0
    var rawBytesByYear: [String: Int64] = [:]
    var pairsByYear: [String: Int] = [:]
    var rawBytesByExtension: [String: Int64] = [:]
}

enum ResourceInfo {
    /// `fileSize` is not public API but is exposed via KVC on PHAssetResource. Fine for a PoC.
    static func size(_ r: PHAssetResource) -> Int64? {
        (r.value(forKey: "fileSize") as? NSNumber)?.int64Value
    }

    static func isRAW(_ r: PHAssetResource) -> Bool {
        guard let t = UTType(r.uniformTypeIdentifier) else { return false }
        return t.conforms(to: .rawImage)
    }

    static func isImageOriginal(_ r: PHAssetResource) -> Bool {
        r.type == .photo || r.type == .alternatePhoto
    }
}

@MainActor
final class InventoryModel: ObservableObject {
    @Published var authStatus: PHAuthorizationStatus = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published var isScanning = false
    @Published var progress: Double = 0
    @Published var summary: InventorySummary?
    @Published var pairs: [PairRecord] = []
    @Published var lastReportURL: URL?
    @Published var error: String?

    let outputDir: URL

    init(outputDir: URL) {
        self.outputDir = outputDir
        loadCached()
    }

    /// Loads the last scan so the pair list is available without rescanning.
    private func loadCached() {
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        if let d = try? Data(contentsOf: outputDir.appendingPathComponent("inventory-summary.json")) {
            summary = try? dec.decode(InventorySummary.self, from: d)
        }
        if let d = try? Data(contentsOf: outputDir.appendingPathComponent("inventory-pairs.json")) {
            pairs = (try? dec.decode([PairRecord].self, from: d)) ?? []
        }
    }

    func requestAccess() async {
        authStatus = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }

    func scan() async {
        guard !isScanning else { return }
        if authStatus != .authorized && authStatus != .limited { await requestAccess() }
        guard authStatus == .authorized || authStatus == .limited else {
            error = "Photos access was not granted."
            return
        }
        isScanning = true
        progress = 0
        error = nil
        let result = await Task.detached(priority: .userInitiated) { [weak self] in
            Self.runScan { p in Task { @MainActor in self?.progress = p } }
        }.value
        summary = result.0
        pairs = result.1.sorted { $0.rawBytes > $1.rawBytes }
        isScanning = false
        progress = 1
        do {
            lastReportURL = try writeReports(summary: result.0, pairs: pairs)
        } catch {
            self.error = "Could not write report: \(error.localizedDescription)"
        }
    }

    /// Strictly read-only: only fetches assets and their resource metadata.
    nonisolated static func runScan(progress: @escaping (Double) -> Void) -> (InventorySummary, [PairRecord]) {
        var s = InventorySummary()
        var pairs: [PairRecord] = []
        let opts = PHFetchOptions()
        opts.includeHiddenAssets = true
        let all = PHAsset.fetchAssets(with: opts)
        s.totalAssets = all.count
        let cal = Calendar(identifier: .gregorian)

        all.enumerateObjects { asset, idx, _ in
            if idx % 200 == 0 { progress(Double(idx) / Double(max(all.count, 1))) }
            guard asset.mediaType == .image else { return }
            s.imageAssets += 1
            let res = PHAssetResource.assetResources(for: asset)
            let originals = res.filter(ResourceInfo.isImageOriginal)
            let raw = originals.first(where: ResourceInfo.isRAW)
            let nonRaw = originals.first(where: { !ResourceInfo.isRAW($0) })

            for r in res where ResourceInfo.size(r) == nil { s.unknownSizeResources += 1 }

            guard let raw else { return }
            let rawSize = ResourceInfo.size(raw) ?? 0
            guard let nonRaw else {
                s.rawOnlyCount += 1
                s.rawOnlyBytes += rawSize
                return
            }
            let jpegSize = ResourceInfo.size(nonRaw) ?? 0
            let others = res.filter { $0 !== raw && $0 !== nonRaw }
            let otherSize = others.reduce(Int64(0)) { $0 + (ResourceInfo.size($1) ?? 0) }
            let hasEdits = res.contains { $0.type == .adjustmentData || $0.type == .fullSizePhoto }
            let rawIsOriginal = raw.type == .photo

            let rec = PairRecord(
                id: asset.localIdentifier,
                creationDate: asset.creationDate,
                isFavorite: asset.isFavorite,
                rawIsOriginal: rawIsOriginal,
                rawFilename: raw.originalFilename,
                rawUTI: raw.uniformTypeIdentifier,
                rawBytes: rawSize,
                jpegFilename: nonRaw.originalFilename,
                jpegUTI: nonRaw.uniformTypeIdentifier,
                jpegBytes: jpegSize,
                otherBytes: otherSize,
                hasEdits: hasEdits
            )
            pairs.append(rec)
            s.pairCount += 1
            s.pairRawBytes += rawSize
            s.pairJpegBytes += jpegSize
            if rawIsOriginal { s.pairsRawIsOriginal += 1 }
            if hasEdits { s.pairsWithEdits += 1 }
            let year = asset.creationDate.map { String(cal.component(.year, from: $0)) } ?? "unknown"
            s.rawBytesByYear[year, default: 0] += rawSize
            s.pairsByYear[year, default: 0] += 1
            let ext = (raw.originalFilename as NSString).pathExtension.uppercased()
            s.rawBytesByExtension[ext.isEmpty ? "?" : ext, default: 0] += rawSize
        }
        progress(1)
        return (s, pairs)
    }

    private func writeReports(summary: InventorySummary, pairs: [PairRecord]) throws -> URL {
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        enc.dateEncodingStrategy = .iso8601
        let summaryURL = outputDir.appendingPathComponent("inventory-summary.json")
        try enc.encode(summary).write(to: summaryURL)

        try enc.encode(pairs).write(to: outputDir.appendingPathComponent("inventory-pairs.json"))
        let iso = ISO8601DateFormatter()
        var csv = "localIdentifier,creationDate,isFavorite,rawIsOriginal,hasEdits,rawFilename,rawUTI,rawBytes,jpegFilename,jpegUTI,jpegBytes,otherBytes\n"
        for p in pairs {
            let fields: [String] = [
                p.id, p.creationDate.map(iso.string) ?? "", "\(p.isFavorite)", "\(p.rawIsOriginal)", "\(p.hasEdits)",
                p.rawFilename, p.rawUTI, "\(p.rawBytes)", p.jpegFilename, p.jpegUTI, "\(p.jpegBytes)", "\(p.otherBytes)"
            ]
            csv += fields.map { "\"\($0.replacingOccurrences(of: "\"", with: "\"\""))\"" }.joined(separator: ",") + "\n"
        }
        try csv.write(to: outputDir.appendingPathComponent("inventory-pairs.csv"), atomically: true, encoding: .utf8)
        return summaryURL
    }
}

extension Int64 {
    var formattedBytes: String { ByteCountFormatter.string(fromByteCount: self, countStyle: .file) }
}
