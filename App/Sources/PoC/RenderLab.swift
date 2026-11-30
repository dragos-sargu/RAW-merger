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
    static let formats: [(String, Double)] = [("heic", 0.6), ("heic", 0.75), ("heic", 0.9), ("heic", 1.0), ("jpeg", 0.8), ("jpeg", 0.92)]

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
                sources.append(("camera", cg, Self.props(u))); notes.append("camera = the pair's own full-size \(u.pathExtension.uppercased()), \(cg.width)x\(cg.height)")
            }
        } else if let src = CGImageSourceCreateWithURL(rawURL as CFURL, nil),
                  let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageIfAbsent: false,
                                                                        kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) {
            sources.append(("camera-preview", cg, meta)); notes.append("camera-preview = small JPEG preview the camera embeds in the RAW (no full-size camera JPEG exists for a RAW-only photo), \(cg.width)x\(cg.height)")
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

// MARK: - Compare state

/// Everything the comparison view shows lives here, so every control change goes through one `reload()`.
@MainActor
final class RenderCompare: ObservableObject {
    @Published private(set) var result: RenderResult?
    @Published private(set) var shown: [String] = []          // variant files, in table order
    @Published private(set) var center = CGPoint(x: 0.5, y: 0.5)
    @Published private(set) var zoom = 1.0
    @Published private(set) var crops: [String: CGImage] = [:]
    @Published private(set) var overview: CGImage?
    @Published private(set) var loading = false
    @Published private(set) var cropFraction = CGSize(width: 0.1, height: 0.1)   // crop size as a fraction of the image

    static let cropPixels = 300
    private var dir: URL?
    private var task: Task<Void, Never>?

    func select(_ r: RenderResult?, dir: URL) {
        result = r; self.dir = dir.appendingPathComponent(r?.name ?? "")
        center = CGPoint(x: 0.5, y: 0.5)
        let defaults = r?.variants.filter { $0.quality == 0.75 || ($0.format == "jpeg" && $0.quality == 0.92) }.map(\.file) ?? []
        shown = defaults.isEmpty ? Array((r?.variants.map(\.file) ?? []).prefix(4)) : defaults
        overview = nil; crops = [:]
        loadOverview()
        reload()
    }

    func isShown(_ file: String) -> Bool { shown.contains(file) }
    func setShown(_ file: String, _ on: Bool) {
        guard let r = result else { return }
        var set = Set(shown); if on { set.insert(file) } else { set.remove(file) }
        shown = r.variants.map(\.file).filter(set.contains)
        reload()
    }
    func setCenter(_ p: CGPoint) { center = CGPoint(x: min(max(p.x, 0), 1), y: min(max(p.y, 0), 1)); reload() }
    func setZoom(_ z: Double) { zoom = z; reload() }

    private func loadOverview() {
        guard let r = result, let dir,
              let v = r.variants.first(where: { $0.source == "apple-raw" }) ?? r.variants.first else { return }
        let u = dir.appendingPathComponent(v.file)
        if let s = CGImageSourceCreateWithURL(u as CFURL, nil) {
            overview = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                                  kCGImageSourceCreateThumbnailWithTransform: true,
                                                                  kCGImageSourceThumbnailMaxPixelSize: 900] as CFDictionary)
        }
    }

    /// Crops the same region (same fraction of the frame) from every shown variant, so renders of different
    /// resolutions line up. At 100% the crop is 300 px of the largest render.
    func reload() {
        guard let r = result, let dir else { return }
        task?.cancel()
        let files = shown, c = center, z = zoom
        let maxW = r.variants.map(\.width).max() ?? 1
        let ref = r.variants.first { $0.width == maxW }
        let side = Double(Self.cropPixels) / z
        cropFraction = CGSize(width: side / Double(maxW), height: side / Double(max(ref?.height ?? 1, 1)))
        loading = true
        task = Task.detached(priority: .userInitiated) { [weak self] in
            var out: [String: CGImage] = [:]
            for f in files {
                if Task.isCancelled { return }
                if let crop = Self.crop(dir.appendingPathComponent(f), center: c, side: side, maxW: maxW) { out[f] = crop }
            }
            if Task.isCancelled { return }
            let result = out
            await MainActor.run { [weak self] in self?.crops = result; self?.loading = false }
        }
    }

    nonisolated static func crop(_ url: URL, center c: CGPoint, side: Double, maxW: Int) -> CGImage? {
        guard let cg = RenderLabModel.decode(url) else { return nil }
        let s = max(Int(side * Double(cg.width) / Double(maxW)), 8)
        let x = min(max(Int(c.x * Double(cg.width)) - s / 2, 0), max(cg.width - s, 0))
        let y = min(max(Int(c.y * Double(cg.height)) - s / 2, 0), max(cg.height - s, 0))
        return cg.cropping(to: CGRect(x: x, y: y, width: s, height: s))
    }

    /// Waits for the current reload; used by the headless self-test.
    func settle() async { await task?.value }
}

// MARK: - UI

struct RenderLabView: View {
    @ObservedObject var model: RenderLabModel
    @StateObject private var cmp = RenderCompare()
    @State private var selected: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Render test").font(.title2.bold())
            Text("Read-only. Renders every photo in the album “\(RenderLabModel.albumName)” from each source as HEIC and JPEG at several qualities. Click anywhere on the overview to choose the spot to compare.")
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
                if let r = cmp.result { CompareDetail(cmp: cmp, r: r) }
                else { Text("Pick a rendered photo").frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
        }
        .padding(20)
        .onAppear { model.refresh() }
        .onChange(of: selected) { _, id in cmp.select(model.results.first { $0.assetID == id }, dir: model.root) }
        .onChange(of: model.results.count) { _, _ in
            if let id = selected { cmp.select(model.results.first { $0.assetID == id }, dir: model.root) }
        }
    }
}

struct CompareDetail: View {
    @ObservedObject var cmp: RenderCompare
    let r: RenderResult
    private let overviewWidth: CGFloat = 340

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 16) {
                    overview
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(r.notes, id: \.self) { Text($0).font(.caption) }
                        HStack {
                            Text("Zoom")
                            Button("100%") { cmp.setZoom(1) }.buttonStyle(.bordered).tint(cmp.zoom == 1 ? .accentColor : nil)
                            Button("200%") { cmp.setZoom(2) }.buttonStyle(.bordered).tint(cmp.zoom == 2 ? .accentColor : nil)
                            Button("400%") { cmp.setZoom(4) }.buttonStyle(.bordered).tint(cmp.zoom == 4 ? .accentColor : nil)
                        }
                        Text(String(format: "Spot: %.0f%% across, %.0f%% down", cmp.center.x * 100, cmp.center.y * 100))
                            .font(.caption).foregroundStyle(.secondary)
                        if cmp.loading { ProgressView().controlSize(.small) }
                    }
                }
                variantList
                crops
            }.padding(.leading, 8).padding(.bottom, 20)
        }
    }

    var overview: some View {
        Group {
            if let img = cmp.overview {
                let h = overviewWidth * CGFloat(img.height) / CGFloat(max(img.width, 1))
                ZStack(alignment: .topLeading) {
                    Image(decorative: img, scale: 1).resizable().frame(width: overviewWidth, height: h)
                    Rectangle().stroke(Color.red, lineWidth: 2)
                        .frame(width: max(overviewWidth * cmp.cropFraction.width, 6), height: max(h * cmp.cropFraction.height, 6))
                        .position(x: cmp.center.x * overviewWidth, y: cmp.center.y * h)
                        .allowsHitTesting(false)
                }
                .frame(width: overviewWidth, height: h)
                .contentShape(Rectangle())
                .gesture(SpatialTapGesture(coordinateSpace: .local).onEnded { v in
                    cmp.setCenter(CGPoint(x: v.location.x / overviewWidth, y: v.location.y / h))
                })
            } else {
                Rectangle().fill(.quaternary).frame(width: overviewWidth, height: overviewWidth * 0.75)
            }
        }
    }

    var variantList: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text("Show").frame(width: 44, alignment: .leading)
                Text("Variant").frame(width: 190, alignment: .leading)
                Text("Size").frame(width: 80, alignment: .trailing)
                Text("% of RAW").frame(width: 70, alignment: .trailing)
                Text("Pixels").frame(width: 100, alignment: .trailing)
                Text("Quality").frame(width: 80, alignment: .trailing)
            }.font(.caption.bold()).foregroundStyle(.secondary)
            ForEach(r.variants) { v in
                HStack {
                    Toggle("", isOn: Binding(get: { cmp.isShown(v.file) }, set: { cmp.setShown(v.file, $0) }))
                        .labelsHidden().toggleStyle(.checkbox).frame(width: 44, alignment: .leading)
                    Text(v.label).frame(width: 190, alignment: .leading)
                    Text(v.bytes.formattedBytes).frame(width: 80, alignment: .trailing)
                    Text(String(format: "%.0f%%", 100 * Double(v.bytes) / Double(max(r.rawBytes, 1)))).frame(width: 70, alignment: .trailing)
                    Text("\(v.width)×\(v.height)").frame(width: 100, alignment: .trailing)
                    Text(v.psnr.map { String(format: "%.1f dB", $0) } ?? "–").frame(width: 80, alignment: .trailing)
                }.font(.callout.monospacedDigit())
            }
            Text("Quality = PSNR against the uncompressed render of the same source. Above ~45 dB differences are hard to see.")
                .font(.caption).foregroundStyle(.secondary).padding(.top, 4)
        }
    }

    var crops: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 310), spacing: 10, alignment: .top)], alignment: .leading, spacing: 10) {
            ForEach(cmp.shown, id: \.self) { f in
                let v = r.variants.first { $0.file == f }
                VStack(alignment: .leading, spacing: 2) {
                    if let img = cmp.crops[f] {
                        Image(decorative: img, scale: 1).interpolation(.none).resizable().frame(width: 300, height: 300)
                    } else {
                        Rectangle().fill(.quaternary).frame(width: 300, height: 300)
                    }
                    Text(v?.label ?? f).font(.caption.bold())
                    Text(v.map { $0.bytes.formattedBytes } ?? "").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
}

// MARK: - Headless self-test (no screen capture needed)

enum RenderCompareSelfTest {
    /// Drives RenderCompare the way the buttons do and writes the crops to render-lab/_selftest/.
    @MainActor static func run(model: RenderLabModel) async -> String {
        guard let r = model.results.first(where: { $0.kind == "raw-only" }) ?? model.results.first else { return "no results" }
        let cmp = RenderCompare()
        let out = model.root.appendingPathComponent("_selftest")
        try? FileManager.default.removeItem(at: out)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        var log: [String] = ["photo \(r.name), \(r.variants.count) variants"]
        func snap(_ tag: String) async -> [String: Data] {
            await cmp.settle()
            var hashes: [String: Data] = [:]
            for f in cmp.shown {
                guard let c = cmp.crops[f] else { log.append("\(tag): \(f) MISSING crop"); continue }
                let u = out.appendingPathComponent("\(tag)_\(f).png")
                if let d = CGImageDestinationCreateWithURL(u as CFURL, UTType.png.identifier as CFString, 1, nil) { CGImageDestinationAddImage(d, c, nil); CGImageDestinationFinalize(d) }
                hashes[f] = (try? Data(contentsOf: u)) ?? Data()
            }
            log.append("\(tag): shown=\(cmp.shown.count) crops=\(cmp.crops.count) center=\(cmp.center) zoom=\(cmp.zoom) sizes=\(cmp.crops.values.map { "\($0.width)" }.sorted().joined(separator: ","))")
            return hashes
        }
        cmp.select(r, dir: model.root)
        let a = await snap("1_default")
        cmp.setCenter(CGPoint(x: 0.2, y: 0.7))
        let b = await snap("2_moved")
        cmp.setZoom(2)
        let c = await snap("3_zoom200")
        let extra = r.variants.map(\.file).first { !cmp.isShown($0) }
        if let extra { cmp.setShown(extra, true) }
        _ = await snap("4_added")
        log.append("move changed crops: \(a.keys.allSatisfy { a[$0] != b[$0] })")
        log.append("zoom changed crops: \(b.keys.allSatisfy { b[$0] != c[$0] })")
        log.append("added variant shown: \(extra.map { cmp.crops[$0] != nil } ?? false)")
        let text = log.joined(separator: "\n")
        try? text.write(to: out.appendingPathComponent("log.txt"), atomically: true, encoding: .utf8)
        return text
    }
}
