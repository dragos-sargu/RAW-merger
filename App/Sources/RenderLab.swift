import SwiftUI
import Photos
import ImageIO
import CoreImage
import UniformTypeIdentifiers

/// Render test: renders each photo in the album "RAW-merger Render Test" from several sources into
/// several formats and qualities, so they can be compared side by side.
/// READ-ONLY on the library: it only reads assets and writes files under reports/render-lab/.
struct RenderVariant: Codable, Identifiable, Hashable {
    var id: String { file }
    let source: String        // apple-raw, camera, photos-edit
    let format: String        // heic, jpeg
    let quality: Double
    let file: String
    let bytes: Int64
    let width: Int
    let height: Int
    let psnr: Double?         // vs the uncompressed render of the same source
    var label: String { "\(source) · \(format.uppercased()) \(Int(quality * 100))" }
}

struct RenderResult: Codable, Identifiable {
    var id: String { assetID }
    let assetID: String
    let name: String
    let kind: String          // pair, raw-only
    let hasEdits: Bool
    let rawBytes: Int64
    let cameraBytes: Int64?   // the camera JPEG/HEIC of a pair
    var variants: [RenderVariant]
    var notes: [String]
}

@MainActor
final class RenderLabModel: ObservableObject {
    static let albumName = "RAW-merger Render Test"
    static let formats: [(String, Double)] = [("heic", 0.6), ("heic", 0.75), ("heic", 0.9), ("jpeg", 0.8), ("jpeg", 0.92)]

    @Published var assets: [PHAsset] = []
    @Published var results: [RenderResult] = []
    @Published var status = ""
    @Published var busy = false

    let root: URL
    init(outputDir: URL) {
        root = outputDir.appendingPathComponent("render-lab")
        load()
    }

    func dir(for r: RenderResult) -> URL { root.appendingPathComponent(r.name) }

    func refresh() {
        let o = PHFetchOptions(); o.predicate = NSPredicate(format: "title == %@", Self.albumName)
        guard let album = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: o).firstObject else {
            assets = []; status = "Create an album named “\(Self.albumName)” in Photos and add a few photos (pairs and RAW-only)."; return
        }
        var list: [PHAsset] = []
        PHAsset.fetchAssets(in: album, options: nil).enumerateObjects { a, _, _ in
            if PHAssetResource.assetResources(for: a).contains(where: { ResourceInfo.isImageOriginal($0) && ResourceInfo.isRAW($0) }) { list.append(a) }
        }
        assets = list
        status = "\(list.count) photos with a RAW in “\(Self.albumName)”. \(results.count) rendered."
    }

    /// Uses the photos picked by the earlier conversion probe instead of the album (no library changes needed).
    func useProbeSamples(outputDir: URL) {
        struct S: Decodable { let id: String }
        let ids = ((try? JSONDecoder().decode([S].self, from: Data(contentsOf: outputDir.appendingPathComponent("convert-probe/samples.json")))) ?? []).map(\.id)
        var list: [PHAsset] = []
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).enumerateObjects { a, _, _ in list.append(a) }
        assets = list
    }

    func renderAll() async {
        busy = true; defer { busy = false; save(); refresh() }
        for (i, a) in assets.enumerated() {
            status = "Rendering \(i + 1) of \(assets.count)…"
            if let r = await render(a) {
                results.removeAll { $0.assetID == r.assetID }
                results.append(r)
                save()
            }
        }
    }

    private func render(_ a: PHAsset) async -> RenderResult? {
        let res = PHAssetResource.assetResources(for: a)
        guard let raw = res.first(where: { ResourceInfo.isImageOriginal($0) && ResourceInfo.isRAW($0) }) else { return nil }
        let cam = res.first(where: { ResourceInfo.isImageOriginal($0) && !ResourceInfo.isRAW($0) })
        let hasEdits = res.contains { $0.type == .adjustmentData || $0.type == .fullSizePhoto }
        let name = (raw.originalFilename as NSString).deletingPathExtension + "_" + String(a.localIdentifier.prefix(4))
        let d = root.appendingPathComponent(name)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        var notes: [String] = []

        let rawURL = d.appendingPathComponent("original." + (raw.originalFilename as NSString).pathExtension.lowercased())
        do { try await Phase2.exportResource(raw, to: rawURL) } catch { notes.append("RAW export failed: \(error.localizedDescription)"); return nil }
        let meta = CGImageSourceCreateWithURL(rawURL as CFURL, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] } ?? [:]

        var sources: [(String, CGImage, [CFString: Any])] = []
        // 1. Apple's RAW engine, default settings (matches how Photos shows a RAW-only photo, ignores Photos edits).
        if let f = CIRAWFilter(imageURL: rawURL), let img = f.outputImage,
           let cg = CIContext().createCGImage(img, from: img.extent, format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.displayP3)) {
            sources.append(("apple-raw", cg, meta))
        } else { notes.append("Core Image could not decode this RAW") }
        // 2. The camera's rendering: the pair's JPEG/HEIC, or the preview embedded in the RAW file.
        if let cam {
            let u = d.appendingPathComponent("camera." + (cam.originalFilename as NSString).pathExtension.lowercased())
            if (try? await Phase2.exportResource(cam, to: u)) != nil, let cg = Self.decode(u) {
                sources.append(("camera", cg, Self.props(u))); notes.append("camera = the pair's own \(u.pathExtension.uppercased()), \(cg.width)x\(cg.height)")
            }
        } else if let src = CGImageSourceCreateWithURL(rawURL as CFURL, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageIfAbsent: false,
                                                                        kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) {
            sources.append(("camera", cg, meta)); notes.append("camera = preview embedded in the RAW, \(cg.width)x\(cg.height)")
        } else { notes.append("no camera preview in the RAW") }
        // 3. Photos' rendered edit, when the photo has edits.
        if hasEdits, let u = await Phase2.editingInputURL(a), !(UTType(filenameExtension: u.pathExtension)?.conforms(to: .rawImage) ?? true),
           let cg = Self.decode(u) {
            sources.append(("photos-edit", cg, meta)); notes.append("photos-edit = Photos' render with your edits, \(cg.width)x\(cg.height)")
        }

        var variants: [RenderVariant] = []
        for (src, cg, m) in sources {
            let reference = Self.pixels(cg)
            for (fmt, q) in Self.formats {
                let file = "\(src)_\(fmt)_\(Int(q * 100)).\(fmt == "heic" ? "heic" : "jpg")"
                let u = d.appendingPathComponent(file)
                Self.encode(cg, meta: m, type: fmt == "heic" ? .heic : .jpeg, quality: q, to: u)
                let bytes = ((try? FileManager.default.attributesOfItem(atPath: u.path)[.size]) as? NSNumber)?.int64Value ?? 0
                var psnr: Double? = nil
                if let ref = reference, let px = Self.decode(u).flatMap({ Self.pixels($0) }) { psnr = Self.psnr(ref, px) }
                variants.append(RenderVariant(source: src, format: fmt, quality: q, file: file, bytes: bytes,
                                              width: cg.width, height: cg.height, psnr: psnr))
            }
        }
        return RenderResult(assetID: a.localIdentifier, name: name, kind: cam == nil ? "raw-only" : "pair", hasEdits: hasEdits,
                            rawBytes: ResourceInfo.size(raw) ?? 0, cameraBytes: cam.flatMap(ResourceInfo.size),
                            variants: variants, notes: notes)
    }

    // MARK: - Image helpers

    nonisolated static func decode(_ u: URL) -> CGImage? {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil) else { return nil }
        return CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                          kCGImageSourceCreateThumbnailWithTransform: true,
                                                          kCGImageSourceThumbnailMaxPixelSize: 20000] as CFDictionary)
    }

    nonisolated static func props(_ u: URL) -> [CFString: Any] {
        CGImageSourceCreateWithURL(u as CFURL, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] } ?? [:]
    }

    nonisolated static func encode(_ cg: CGImage, meta: [CFString: Any], type: UTType, quality: Double, to url: URL) {
        try? FileManager.default.removeItem(at: url)
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else { return }
        var p: [CFString: Any] = [:]
        for k in [kCGImagePropertyExifDictionary, kCGImagePropertyGPSDictionary, kCGImagePropertyTIFFDictionary,
                  kCGImagePropertyIPTCDictionary, kCGImagePropertyExifAuxDictionary] { if let v = meta[k] { p[k] = v } }
        p[kCGImagePropertyOrientation] = 1
        if var t = p[kCGImagePropertyTIFFDictionary] as? [CFString: Any] { t[kCGImagePropertyTIFFOrientation] = 1; p[kCGImagePropertyTIFFDictionary] = t }
        p[kCGImageDestinationLossyCompressionQuality] = quality
        CGImageDestinationAddImage(dest, cg, p as CFDictionary)
        CGImageDestinationFinalize(dest)
    }

    /// Full-resolution 8-bit RGBA pixels in Display P3.
    nonisolated static func pixels(_ cg: CGImage) -> [UInt8]? {
        let w = cg.width, h = cg.height
        var buf = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpace(name: CGColorSpace.displayP3)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        return buf
    }

    nonisolated static func psnr(_ a: [UInt8], _ b: [UInt8]) -> Double? {
        guard a.count == b.count else { return nil }
        var sq = 0.0, n = 0.0
        a.withUnsafeBufferPointer { pa in b.withUnsafeBufferPointer { pb in
            var i = 0
            while i < pa.count { for c in 0..<3 { let d = Double(Int(pa[i + c]) - Int(pb[i + c])); sq += d * d }; n += 3; i += 4 }
        } }
        let mse = sq / max(n, 1)
        return mse == 0 ? 99 : 10 * log10(255 * 255 / mse)
    }

    // MARK: - Persistence

    private var resultsURL: URL { root.appendingPathComponent("results.json") }
    private func load() {
        if let d = try? Data(contentsOf: resultsURL) { results = (try? JSONDecoder().decode([RenderResult].self, from: d)) ?? [] }
    }
    func save() { Phase2.write(results, to: resultsURL) }
}

// MARK: - UI

struct RenderLabView: View {
    @ObservedObject var model: RenderLabModel
    @State private var selected: String?
    @State private var shown: Set<String> = []
    @State private var center = CGPoint(x: 0.5, y: 0.5)   // crop center, as a fraction of the image
    @State private var zoom = 1.0
    @State private var crops: [String: NSImage] = [:]
    @State private var overview: NSImage?

    var current: RenderResult? { model.results.first { $0.assetID == selected } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Render test").font(.title2.bold())
            Text("Read-only. Renders every photo in the album “\(RenderLabModel.albumName)” from each source (Apple's RAW engine, the camera's own JPEG or preview, Photos' edit) as HEIC and JPEG at several qualities. Click the overview to move the crop.")
                .foregroundStyle(.secondary)
            HStack {
                Button("Refresh") { model.refresh() }
                Button(model.busy ? "Rendering…" : "Render all") { Task { await model.renderAll() } }.disabled(model.busy || model.assets.isEmpty)
                Button("Show files") { NSWorkspace.shared.activateFileViewerSelecting([model.root]) }
                Text(model.status).foregroundStyle(.secondary)
            }
            HSplitView {
                List(model.results, selection: $selected) { r in
                    VStack(alignment: .leading) {
                        Text(r.name).bold()
                        Text("\(r.kind)\(r.hasEdits ? ", edited" : ""), RAW \(r.rawBytes.formattedBytes)").font(.caption).foregroundStyle(.secondary)
                    }.tag(r.assetID)
                }.frame(minWidth: 200, maxWidth: 260)
                if let r = current { detail(r) } else { Text("Pick a rendered photo").frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
        }
        .padding(20)
        .onAppear { model.refresh() }
        .onChange(of: selected) { _, _ in
            guard let r = current else { return }
            shown = Set(r.variants.filter { $0.quality == 0.75 || ($0.format == "jpeg" && $0.quality == 0.92) }.map(\.file))
            center = CGPoint(x: 0.5, y: 0.5); loadOverview(r); reloadCrops(r)
        }
    }

    @ViewBuilder func detail(_ r: RenderResult) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 16) {
                    if let overview {
                        GeometryReader { g in
                            Image(nsImage: overview).resizable().scaledToFit()
                                .overlay(alignment: .topLeading) {
                                    Rectangle().stroke(.red, lineWidth: 2)
                                        .frame(width: 24, height: 24)
                                        .offset(x: center.x * g.size.width - 12, y: center.y * g.size.height - 12)
                                }
                                .onTapGesture { p in
                                    center = CGPoint(x: p.x / g.size.width, y: p.y / g.size.height); reloadCrops(r)
                                }
                        }
                        .aspectRatio(overview.size.width / max(overview.size.height, 1), contentMode: .fit)
                        .frame(width: 320)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(r.notes, id: \.self) { Text($0).font(.caption) }
                        Picker("Zoom", selection: $zoom) { Text("100%").tag(1.0); Text("200%").tag(2.0) }
                            .pickerStyle(.segmented).frame(width: 180).onChange(of: zoom) { _, _ in reloadCrops(r) }
                    }
                }
                Table(r.variants) {
                    TableColumn("Show") { v in
                        Toggle("", isOn: Binding(get: { shown.contains(v.file) },
                                                 set: { on in if on { shown.insert(v.file) } else { shown.remove(v.file) }; reloadCrops(r) }))
                    }.width(40)
                    TableColumn("Variant") { Text($0.label) }
                    TableColumn("Size") { Text($0.bytes.formattedBytes) }
                    TableColumn("% of RAW") { v in Text(String(format: "%.0f%%", 100 * Double(v.bytes) / Double(max(r.rawBytes, 1)))) }
                    TableColumn("Pixels") { Text("\($0.width)×\($0.height)") }
                    TableColumn("Quality (PSNR)") { v in Text(v.psnr.map { String(format: "%.1f dB", $0) } ?? "–") }
                }.frame(height: 360)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 8)], spacing: 8) {
                    ForEach(r.variants.filter { shown.contains($0.file) }) { v in
                        VStack(alignment: .leading, spacing: 2) {
                            if let img = crops[v.file] { Image(nsImage: img).interpolation(.none).resizable().frame(width: 300, height: 300) }
                            else { Rectangle().fill(.quaternary).frame(width: 300, height: 300) }
                            Text(v.label).font(.caption.bold())
                            Text(v.bytes.formattedBytes).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }.padding(.leading, 8)
        }
    }

    func loadOverview(_ r: RenderResult) {
        guard let v = r.variants.first(where: { $0.source == "apple-raw" }) ?? r.variants.first else { overview = nil; return }
        let u = model.dir(for: r).appendingPathComponent(v.file)
        if let s = CGImageSourceCreateWithURL(u as CFURL, nil),
           let cg = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                               kCGImageSourceCreateThumbnailWithTransform: true,
                                                               kCGImageSourceThumbnailMaxPixelSize: 800] as CFDictionary) {
            overview = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }
    }

    /// Crops the same region (by fraction of the image) from each shown variant, so different resolutions line up.
    func reloadCrops(_ r: RenderResult) {
        let dir = model.dir(for: r), c = center, z = zoom
        let files = r.variants.filter { shown.contains($0.file) }.map(\.file)
        let maxW = r.variants.map(\.width).max() ?? 1
        Task.detached {
            var out: [String: NSImage] = [:]
            for f in files {
                guard let cg = RenderLabModel.decode(dir.appendingPathComponent(f)) else { continue }
                // Same field of view for every variant: 300 px at 100% on the largest render.
                let side = Int(300.0 / z * Double(cg.width) / Double(maxW))
                let x = min(max(Int(c.x * Double(cg.width)) - side / 2, 0), cg.width - side)
                let y = min(max(Int(c.y * Double(cg.height)) - side / 2, 0), cg.height - side)
                if let crop = cg.cropping(to: CGRect(x: x, y: y, width: side, height: side)) {
                    out[f] = NSImage(cgImage: crop, size: NSSize(width: side, height: side))
                }
            }
            let result = out
            await MainActor.run { crops = result }
        }
    }
}
