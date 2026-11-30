import Foundation
import Photos
import ImageIO
import CoreImage
import AppKit
import UniformTypeIdentifiers

/// PoC phase 2 probes. Everything here is READ-ONLY on the Photos library:
/// it reads assets and writes files under the reports folder, nothing else.
///
///   --p2-meta-scan          album and shared-album membership of every pair -> p2-meta-scan.json
///   --p2-convert-probe      renders a few RAW-only photos (and 2 pairs) several ways -> convert-probe/
///   --p2-compare            compares the rendered files against the Photos render -> convert-probe/compare.json
enum Phase2 {

    // MARK: - Album / shared album scan

    struct AlbumCount: Codable { let title: String; let kind: String; let pairs: Int; let assets: Int; let canAddContent: Bool }
    struct MetaScan: Codable {
        var pairs = 0
        var pairsInAnyUserAlbum = 0
        var userAlbums: [AlbumCount] = []
        var sharedAlbums: [AlbumCount] = []
        var sharedAlbumAssetIDsMatchingLibraryPairs = 0
        var sharedAlbumAssetSourceTypes: [String: Int] = [:]
        var note = ""
    }

    static func metaScan(outputDir: URL) {
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let pairs = (try? dec.decode([PairRecord].self, from: Data(contentsOf: outputDir.appendingPathComponent("inventory-pairs.json")))) ?? []
        let pairIDs = Set(pairs.map(\.id))
        var scan = MetaScan(); scan.pairs = pairs.count
        var inAlbum = Set<String>()

        func count(_ col: PHAssetCollection, kind: String) -> (AlbumCount, Set<String>) {
            var ids = Set<String>()
            var srcTypes: [String: Int] = [:]
            PHAsset.fetchAssets(in: col, options: nil).enumerateObjects { a, _, _ in
                ids.insert(a.localIdentifier)
                srcTypes["\(a.sourceType.rawValue)", default: 0] += 1
            }
            if kind == "shared" { for (k, v) in srcTypes { scan.sharedAlbumAssetSourceTypes[k, default: 0] += v } }
            return (AlbumCount(title: col.localizedTitle ?? "?", kind: kind, pairs: ids.intersection(pairIDs).count,
                               assets: ids.count, canAddContent: col.canPerform(.addContent)), ids)
        }

        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumRegular, options: nil).enumerateObjects { col, _, _ in
            let (c, ids) = count(col, kind: "regular")
            scan.userAlbums.append(c); inAlbum.formUnion(ids.intersection(pairIDs))
        }
        PHAssetCollection.fetchAssetCollections(with: .album, subtype: .albumCloudShared, options: nil).enumerateObjects { col, _, _ in
            let (c, ids) = count(col, kind: "shared")
            scan.sharedAlbums.append(c)
            scan.sharedAlbumAssetIDsMatchingLibraryPairs += ids.intersection(pairIDs).count
        }
        scan.pairsInAnyUserAlbum = inAlbum.count
        scan.userAlbums.sort { $0.pairs > $1.pairs }
        scan.sharedAlbums.sort { $0.assets > $1.assets }
        scan.note = "Shared album items are separate assets (own IDs). A match count of 0 means deleting a library original does not touch shared albums."
        write(scan, to: outputDir.appendingPathComponent("p2-meta-scan.json"))
    }

    // MARK: - RAW -> JPEG conversion probe

    struct Sample: Codable { let id: String; let name: String; let kind: String; let rawFilename: String; let rawUTI: String; let hasEdits: Bool; let created: Date? }

    static func convertProbe(outputDir: URL) async {
        let root = outputDir.appendingPathComponent("convert-probe")
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let samples = pickSamples()
        write(samples, to: root.appendingPathComponent("samples.json"))
        var log: [String] = []
        for s in samples {
            guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [s.id], options: nil).firstObject else { continue }
            let dir = root.appendingPathComponent(s.name)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let res = PHAssetResource.assetResources(for: asset)
            guard let rawRes = res.first(where: { ResourceInfo.isImageOriginal($0) && ResourceInfo.isRAW($0) }) else { continue }
            let rawURL = dir.appendingPathComponent("0_original_" + rawRes.originalFilename)
            do { try await exportResource(rawRes, to: rawURL) } catch { log.append("\(s.name) raw export: \(error)"); continue }
            let rawMeta = CGImageSourceCreateWithURL(rawURL as CFURL, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] } ?? [:]

            // A: whatever PhotoKit hands out as the current image data
            if let (data, uti) = await currentImageData(asset) {
                let ext = UTType(uti)?.preferredFilenameExtension ?? "bin"
                try? data.write(to: dir.appendingPathComponent("A_photokit_current.\(ext)"))
                log.append("\(s.name) A uti=\(uti)")
            } else { log.append("\(s.name) A failed") }

            // B: Photos' own full-size render (what the app displays), re-encoded as JPEG with the RAW's metadata
            if let cg = await fullSizeRender(asset) {
                saveJPEG(cg, meta: rawMeta, to: dir.appendingPathComponent("B_photos_render.jpg"))
                saveHEIC(cg, meta: rawMeta, to: dir.appendingPathComponent("B_photos_render.heic"))
            } else { log.append("\(s.name) B failed") }

            // C: content editing input full-size image (Photos renders this for RAW assets)
            if let url = await editingInputURL(asset) {
                let dst = dir.appendingPathComponent("C_editing_input." + url.pathExtension.lowercased())
                try? FileManager.default.removeItem(at: dst)
                do { try FileManager.default.copyItem(at: url, to: dst); log.append("\(s.name) C \(url.lastPathComponent)") }
                catch { log.append("\(s.name) C copy failed: \(error)") }
            } else { log.append("\(s.name) C failed") }

            // D: Core Image RAW filter with default settings (Apple's RAW engine, no Photos edits)
            if let f = CIRAWFilter(imageURL: rawURL), let img = f.outputImage {
                let ctx = CIContext()
                if let cg = ctx.createCGImage(img, from: img.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.displayP3)) {
                    saveJPEG(cg, meta: rawMeta, to: dir.appendingPathComponent("D_cirawfilter.jpg"))
                }
            } else { log.append("\(s.name) D failed") }

            // E: JPEG preview embedded in the RAW file by the camera
            if let src = CGImageSourceCreateWithURL(rawURL as CFURL, nil),
               let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageIfAbsent: false,
                                                                     kCGImageSourceCreateThumbnailFromImageAlways: false,
                                                                     kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) {
                saveJPEG(cg, meta: rawMeta, to: dir.appendingPathComponent("E_embedded_preview.jpg"))
            } else { log.append("\(s.name) E none") }

            // G: for pairs, the camera's own JPEG
            if let jpg = res.first(where: { ResourceInfo.isImageOriginal($0) && !ResourceInfo.isRAW($0) }) {
                try? await exportResource(jpg, to: dir.appendingPathComponent("G_camera_jpeg." + ((jpg.originalFilename as NSString).pathExtension.lowercased())))
            }
        }
        try? log.joined(separator: "\n").write(to: root.appendingPathComponent("probe-log.txt"), atomically: true, encoding: .utf8)
    }

    /// 4 RAW-only (unedited, mixed cameras/years), 1 edited RAW-only, 2 unedited pairs.
    static func pickSamples() -> [Sample] {
        let opts = PHFetchOptions()
        opts.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let all = PHAsset.fetchAssets(with: .image, options: opts)
        var rawOnly: [Sample] = [], edited: [Sample] = [], pairs: [Sample] = []
        var seenKey = Set<String>()
        all.enumerateObjects { a, _, stop in
            let res = PHAssetResource.assetResources(for: a)
            let originals = res.filter(ResourceInfo.isImageOriginal)
            guard let raw = originals.first(where: ResourceInfo.isRAW) else { return }
            let hasEdits = res.contains { $0.type == .adjustmentData || $0.type == .fullSizePhoto }
            let isPair = originals.contains { !ResourceInfo.isRAW($0) }
            let year = Calendar.current.component(.year, from: a.creationDate ?? .distantPast)
            let ext = (raw.originalFilename as NSString).pathExtension.uppercased()
            let key = "\(ext)-\(year)-\(isPair)"
            func make(_ kind: String) -> Sample {
                Sample(id: a.localIdentifier, name: "\(kind)_\(year)_\((raw.originalFilename as NSString).deletingPathExtension)",
                       kind: kind, rawFilename: raw.originalFilename, rawUTI: raw.uniformTypeIdentifier, hasEdits: hasEdits, created: a.creationDate)
            }
            if isPair {
                if !hasEdits, pairs.count < 2, !seenKey.contains(key) { pairs.append(make("pair")); seenKey.insert(key) }
            } else if hasEdits {
                if edited.isEmpty { edited.append(make("rawonly-edited")) }
            } else if rawOnly.count < 4, !seenKey.contains(key) {
                rawOnly.append(make("rawonly")); seenKey.insert(key)
            }
            if rawOnly.count >= 4, edited.count >= 1, pairs.count >= 2 { stop.pointee = true }
        }
        return rawOnly + edited + pairs
    }

    // MARK: - Compare

    struct Row: Codable { let sample: String; let variant: String; let width: Int; let height: Int; let bytes: Int64
        let hasDate: Bool; let hasGPS: Bool; let hasCamera: Bool; let hasLens: Bool; let colorProfile: String
        var meanAbsDiffVsReference: Double?; var psnrVsReference: Double? }

    static func compare(outputDir: URL) {
        let root = outputDir.appendingPathComponent("convert-probe")
        let fm = FileManager.default
        var rows: [Row] = []
        let samples = ((try? fm.contentsOfDirectory(atPath: root.path)) ?? []).filter { s in
            var d: ObjCBool = false; return fm.fileExists(atPath: root.appendingPathComponent(s).path, isDirectory: &d) && d.boolValue
        }.sorted()
        for s in samples {
            let dir = root.appendingPathComponent(s)
            let files = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { !$0.hasPrefix("0_") && !$0.hasPrefix(".") && !$0.hasPrefix("crops") }.sorted()
            // Reference = what Photos itself exports ("F", via the Photos Export command), else Photos' render (B).
            let refName = files.first { $0.hasPrefix("F_") } ?? files.first { $0 == "B_photos_render.jpg" }
            let ref = refName.flatMap { loadSmall(dir.appendingPathComponent($0)) }
            var crops: [(String, CGImage)] = []
            for f in files {
                let url = dir.appendingPathComponent(f)
                guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { continue }
                let p = (CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]) ?? [:]
                let exif = p[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
                let tiff = p[kCGImagePropertyTIFFDictionary] as? [CFString: Any] ?? [:]
                let rawW = p[kCGImagePropertyPixelWidth] as? Int ?? 0, rawH = p[kCGImagePropertyPixelHeight] as? Int ?? 0
                let rotated = [5, 6, 7, 8].contains(p[kCGImagePropertyOrientation] as? Int ?? 1)
                var r = Row(sample: s, variant: f, width: rotated ? rawH : rawW, height: rotated ? rawW : rawH,
                            bytes: ((try? fm.attributesOfItem(atPath: url.path)[.size]) as? NSNumber)?.int64Value ?? 0,
                            hasDate: exif[kCGImagePropertyExifDateTimeOriginal] != nil,
                            hasGPS: p[kCGImagePropertyGPSDictionary] != nil,
                            hasCamera: tiff[kCGImagePropertyTIFFModel] != nil,
                            hasLens: exif[kCGImagePropertyExifLensModel] != nil,
                            colorProfile: p[kCGImagePropertyProfileName] as? String ?? "?")
                let isRAWFile = UTType(filenameExtension: url.pathExtension)?.conforms(to: .rawImage) ?? false
                if let ref, !isRAWFile, let img = loadSmall(url) {
                    let (mad, psnr) = diff(img, ref)
                    r.meanAbsDiffVsReference = mad; r.psnrVsReference = psnr
                }
                rows.append(r)
                if !isRAWFile, let c = centerCrop(url, size: 500) { crops.append((f, c)) }
            }
            if let sheet = contactSheet(crops) { saveJPEG(sheet, meta: [:], to: dir.appendingPathComponent("crops.jpg")) }
        }
        write(rows, to: root.appendingPathComponent("compare.json"))
    }

    /// Image scaled to 1024 px wide, orientation applied, drawn into sRGB RGBA8.
    static func loadSmall(_ url: URL) -> [UInt8]? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                    kCGImageSourceCreateThumbnailWithTransform: true,
                                                                    kCGImageSourceThumbnailMaxPixelSize: 4096] as CFDictionary) else { return nil }
        let w = 1024, h = 1024 * cg.height / max(cg.width, 1)
        // Normalize to a fixed 1024x683-ish box so different aspect crops still compare roughly.
        var buf = [UInt8](repeating: 0, count: w * 768 * 4)
        guard h > 0, let ctx = CGContext(data: &buf, width: w, height: 768, bitsPerComponent: 8, bytesPerRow: w * 4,
                                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.interpolationQuality = .high
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: 768))
        return buf
    }

    static func diff(_ a: [UInt8], _ b: [UInt8]) -> (Double, Double) {
        guard a.count == b.count else { return (-1, -1) }
        var sumAbs = 0.0, sumSq = 0.0, n = 0.0
        for i in stride(from: 0, to: a.count, by: 4) {
            for c in 0..<3 { let d = Double(Int(a[i + c]) - Int(b[i + c])); sumAbs += abs(d); sumSq += d * d; n += 1 }
        }
        let mse = sumSq / n
        return (sumAbs / n, mse == 0 ? 99 : 10 * log10(255 * 255 / mse))
    }

    static func centerCrop(_ url: URL, size: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let full = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                      kCGImageSourceCreateThumbnailWithTransform: true,
                                                                      kCGImageSourceThumbnailMaxPixelSize: 20000] as CFDictionary) else { return nil }
        return full.cropping(to: CGRect(x: (full.width - size) / 2, y: (full.height - size) / 2, width: size, height: size))
    }

    static func contactSheet(_ items: [(String, CGImage)]) -> CGImage? {
        guard !items.isEmpty else { return nil }
        let cell = 500, label = 28, cols = min(items.count, 4), rowsN = (items.count + cols - 1) / cols
        let W = cols * cell, H = rowsN * (cell + label)
        guard let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(.white); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        for (i, (name, img)) in items.enumerated() {
            let x = (i % cols) * cell, yTop = H - (i / cols) * (cell + label)
            ctx.draw(img, in: CGRect(x: x, y: yTop - label - cell, width: cell, height: cell))
            (name as NSString).draw(at: NSPoint(x: x + 6, y: yTop - label + 6),
                                    withAttributes: [.font: NSFont.systemFont(ofSize: 15), .foregroundColor: NSColor.black])
        }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    // MARK: - PhotoKit helpers

    static func exportResource(_ r: PHAssetResource, to url: URL) async throws {
        try? FileManager.default.removeItem(at: url)
        let o = PHAssetResourceRequestOptions(); o.isNetworkAccessAllowed = true
        try await PHAssetResourceManager.default().writeData(for: r, toFile: url, options: o)
    }

    static func currentImageData(_ a: PHAsset) async -> (Data, String)? {
        await withCheckedContinuation { cont in
            let o = PHImageRequestOptions(); o.version = .current; o.deliveryMode = .highQualityFormat; o.isNetworkAccessAllowed = true
            PHImageManager.default().requestImageDataAndOrientation(for: a, options: o) { data, uti, _, _ in
                cont.resume(returning: data.flatMap { d in uti.map { (d, $0) } })
            }
        }
    }

    static func fullSizeRender(_ a: PHAsset) async -> CGImage? {
        await withCheckedContinuation { cont in
            let o = PHImageRequestOptions(); o.version = .current; o.deliveryMode = .highQualityFormat
            o.resizeMode = .none; o.isNetworkAccessAllowed = true; o.isSynchronous = false
            var done = false
            PHImageManager.default().requestImage(for: a, targetSize: PHImageManagerMaximumSize, contentMode: .default, options: o) { img, info in
                if done { return }
                if (info?[PHImageResultIsDegradedKey] as? Bool) == true { return }
                done = true
                var r = CGRect(origin: .zero, size: img?.size ?? .zero)
                cont.resume(returning: img?.cgImage(forProposedRect: &r, context: nil, hints: nil))
            }
        }
    }

    static func editingInputURL(_ a: PHAsset) async -> URL? {
        await withCheckedContinuation { cont in
            let o = PHContentEditingInputRequestOptions(); o.isNetworkAccessAllowed = true
            a.requestContentEditingInput(with: o) { input, _ in cont.resume(returning: input?.fullSizeImageURL) }
        }
    }

    // MARK: - Writing

    static func saveJPEG(_ cg: CGImage, meta: [CFString: Any], to url: URL) { save(cg, meta: meta, type: .jpeg, to: url) }
    static func saveHEIC(_ cg: CGImage, meta: [CFString: Any], to url: URL) { save(cg, meta: meta, type: .heic, to: url) }

    static func save(_ cg: CGImage, meta: [CFString: Any], type: UTType, to url: URL) {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else { return }
        var props: [CFString: Any] = [:]
        for k in [kCGImagePropertyExifDictionary, kCGImagePropertyGPSDictionary, kCGImagePropertyTIFFDictionary,
                  kCGImagePropertyIPTCDictionary, kCGImagePropertyExifAuxDictionary] { if let v = meta[k] { props[k] = v } }
        // Pixels are already upright, so drop the RAW's orientation.
        props[kCGImagePropertyOrientation] = 1
        if var tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any] { tiff[kCGImagePropertyTIFFOrientation] = 1; props[kCGImagePropertyTIFFDictionary] = tiff }
        props[kCGImageDestinationLossyCompressionQuality] = 0.92
        CGImageDestinationAddImage(dest, cg, props as CFDictionary)
        CGImageDestinationFinalize(dest)
    }

    static func write<T: Encodable>(_ v: T, to url: URL) {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]; enc.dateEncodingStrategy = .iso8601
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? enc.encode(v).write(to: url)
    }
}

/// Title, caption and keywords have no PhotoKit API, but Photos' AppleScript dictionary can read and write them.
/// The AppleScript `id` of a media item is the PHAsset localIdentifier.
enum ScriptMetadata {
    struct Values: Codable { var title: String?; var caption: String?; var keywords: [String] }

    static func read(_ id: String) -> Values? {
        let src = """
        tell application "Photos"
            set m to media item id "\(id)"
            set t to name of m
            set d to description of m
            set k to keywords of m
            if t is missing value then set t to ""
            if d is missing value then set d to ""
            if k is missing value then set k to {}
            return {t, d, k}
        end tell
        """
        var err: NSDictionary?
        guard let r = NSAppleScript(source: src)?.executeAndReturnError(&err), r.numberOfItems == 3 else { return nil }
        let t = r.atIndex(1)?.stringValue ?? "", d = r.atIndex(2)?.stringValue ?? ""
        var kw: [String] = []
        if let list = r.atIndex(3), list.numberOfItems > 0 { for i in 1...list.numberOfItems { if let s = list.atIndex(i)?.stringValue { kw.append(s) } } }
        return Values(title: t.isEmpty ? nil : t, caption: d.isEmpty ? nil : d, keywords: kw)
    }

    /// Copies title, caption and keywords from one item to another. Does nothing when the source has none.
    @discardableResult
    static func copy(from src: String, to dst: String) -> Bool {
        guard let v = read(src), v.title != nil || v.caption != nil || !v.keywords.isEmpty else { return true }
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        var lines = ["tell application \"Photos\"", "set m to media item id \(q(dst))"]
        if let t = v.title { lines.append("set name of m to \(q(t))") }
        if let c = v.caption { lines.append("set description of m to \(q(c))") }
        if !v.keywords.isEmpty { lines.append("set keywords of m to {\(v.keywords.map(q).joined(separator: ", "))}") }
        lines.append("end tell")
        var err: NSDictionary?
        NSAppleScript(source: lines.joined(separator: "\n"))?.executeAndReturnError(&err)
        return err == nil
    }
}
