import SwiftUI
import CoreImage
import ImageIO

/// Renders one of the owner's photos at each quality, for M12 (S9). Reads the library; writes only to a cache folder.
@MainActor
final class QualityPreview: ObservableObject {
    struct Level: Identifiable, Equatable {
        var id: Int { quality }
        let quality: Int          // 0 = the original (the Apple render, uncompressed)
        let bytes: Int64
        let image: CGImage
        static func == (a: Level, b: Level) -> Bool { a.quality == b.quality && a.bytes == b.bytes }
    }

    nonisolated static let qualities = [60, 75, 90, 100]

    @Published private(set) var levels: [Level] = []
    @Published private(set) var rawBytes: Int64 = 0
    @Published private(set) var loading = false
    @Published private(set) var failure: String?
    /// The spot shown, as a fraction of the photo (0…1). Dragging any crop moves it (S9 #3).
    @Published var center = CGPoint(x: 0.5, y: 0.5)

    private let library: LibraryIndex
    private let store: PhotoStore
    private let cache: URL
    private var candidates: [LibraryItem] = []
    private var index = 0

    init(library: LibraryIndex, store: PhotoStore, cache: URL) {
        self.library = library
        self.store = store
        self.cache = cache
    }

    /// The default sample is a recent pair (S9 #3); RAW-only photos are used when there are no pairs.
    func loadIfNeeded() {
        guard levels.isEmpty, !loading else { return }
        let items = library.ordered.filter { !$0.hasEdits }
        candidates = items.filter { $0.kind == .pair } + items.filter { $0.kind == .rawOnly }
        index = 0
        Task { await load() }
    }

    func useAnotherPhoto() {
        guard candidates.count > 1, !loading else { return }
        index = (index + 1) % candidates.count
        Task { await load() }
    }

    private func load() async {
        guard candidates.indices.contains(index) else { failure = "No photo with a RAW to compare yet."; return }
        let item = candidates[index]
        loading = true
        failure = nil
        defer { loading = false }
        let dir = cache.appendingPathComponent("quality-sample")
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let raw = dir.appendingPathComponent(item.rawFilename)
        do {
            try await store.exportRAW(of: item.id, to: raw)
            let made = try await Task.detached { try Self.render(raw, dir: dir) }.value
            rawBytes = item.rawBytes
            levels = made
            if let original = made.first?.image { center = Self.detailSpot(original, side: SettingsView.cropPixels) }
        } catch {
            failure = "Couldn’t render a sample: \(error.localizedDescription)"
        }
    }

    nonisolated static func render(_ raw: URL, dir: URL) throws -> [Level] {
        guard let f = CIRAWFilter(imageURL: raw), let img = f.outputImage,
              let cg = Renderer.context.createCGImage(img, from: img.extent, format: .RGBA8,
                                                 colorSpace: CGColorSpace(name: CGColorSpace.displayP3)) else {
            throw Renderer.Failure.cannotRender
        }
        var out = [Level(quality: 0, bytes: 0, image: cg)]
        for q in qualities {
            let u = dir.appendingPathComponent("q\(q).heic")
            try Renderer.writeHEIC(cg, metadataFrom: raw, quality: q, to: u)
            let bytes = ((try? FileManager.default.attributesOfItem(atPath: u.path)[.size]) as? NSNumber)?.int64Value ?? 0
            guard let src = CGImageSourceCreateWithURL(u as CFURL, nil), let back = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
                throw Renderer.Failure.cannotRead
            }
            out.append(Level(quality: q, bytes: bytes, image: back))
        }
        return out
    }

    /// The spot with the most fine detail (edges, texture), where compression shows first. Works on a full-size grey
    /// copy, since fine detail disappears in a smaller one: for every 4th pixel, how much it differs from its right and
    /// lower neighbours, summed per square of `side` pixels.
    nonisolated static func detailSpot(_ image: CGImage, side: Int) -> CGPoint {
        let w = image.width, h = image.height
        guard w > side, h > side else { return CGPoint(x: 0.5, y: 0.5) }
        var px = [UInt8](repeating: 0, count: w * h)
        let drawn: Bool = px.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return CGPoint(x: 0.5, y: 0.5) }
        let step = 4, half = side / 2
        let cols = (w - 1) / half, rows = (h - 1) / half
        var cell = [Int](repeating: 0, count: cols * rows)        // detail per half-square cell
        for y in stride(from: 0, to: rows * half, by: step) {
            let r = y * w
            for x in stride(from: 0, to: cols * half, by: step) {
                let v = Int(px[r + x])
                cell[(y / half) * cols + x / half] += abs(v - Int(px[r + x + 1])) + abs(v - Int(px[r + w + x]))
            }
        }
        var best = -1, bx = 0, by = 0
        for cy in 0..<max(rows - 1, 1) { for cx in 0..<max(cols - 1, 1) {
            let sum = cell[cy * cols + cx] + (cx + 1 < cols ? cell[cy * cols + cx + 1] : 0)
                + (cy + 1 < rows ? cell[(cy + 1) * cols + cx] : 0) + (cx + 1 < cols && cy + 1 < rows ? cell[(cy + 1) * cols + cx + 1] : 0)
            if sum > best { best = sum; bx = cx; by = cy }
        } }
        // Row 0 of the bitmap is the top of the photo, as in `cropping(to:)`.
        return CGPoint(x: Double(bx * half + half) / Double(w), y: Double(by * half + half) / Double(h))
    }

    /// A square of `side` pixels around `center`, at 100%.
    func crop(_ l: Level, side: Int) -> CGImage? {
        let w = l.image.width, h = l.image.height
        let x = min(max(Int(center.x * Double(w)) - side / 2, 0), max(w - side, 0))
        let y = min(max(Int(center.y * Double(h)) - side / 2, 0), max(h - side, 0))
        return l.image.cropping(to: CGRect(x: x, y: y, width: min(side, w), height: min(side, h)))
    }

    func pan(by d: CGSize, side: CGFloat, from start: CGPoint) {
        guard let l = levels.first else { return }
        center = CGPoint(x: min(max(start.x - d.width * 2 / Double(l.image.width), 0), 1),
                         y: min(max(start.y - d.height * 2 / Double(l.image.height), 0), 1))
    }

    /// For the screenshot mode: levels made from local files.
    func show(_ levels: [Level], rawBytes: Int64) {
        self.levels = levels; self.rawBytes = rawBytes
        if let o = levels.first?.image { center = Self.detailSpot(o, side: SettingsView.cropPixels) }
    }
}

/// M12 Settings (S9): the native Settings window, quality only (0011 item 5).
struct SettingsView: View {
    @ObservedObject var preview: QualityPreview
    @AppStorage("quality") private var quality = 90
    @State private var dragStart: CGPoint?

    static let cropPixels = 240

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Quality").font(.system(size: 13, weight: .semibold))
            HStack(spacing: 10) {
                card(quality: 0, title: "Original", size: preview.rawBytes > 0 ? "RAW, \(preview.rawBytes.bytesText)" : "RAW")
                ForEach(QualityPreview.qualities, id: \.self) { q in
                    let bytes = preview.levels.first { $0.quality == q }?.bytes
                    card(quality: q, title: "\(q)", size: bytes.map { sizeText($0) } ?? "–")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Quality")
            HStack(spacing: 4) {
                if let f = preview.failure {
                    Text(f).foregroundStyle(.orange)
                } else {
                    Text("The same spot of one of your photos at 100%. Drag to move it.")
                }
                Button("Use another photo") { preview.useAnotherPhoto() }.buttonStyle(.link)
            }
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 28)
        .padding(.top, 16)
        .padding(.bottom, 24)
        .frame(width: 720)
        .onAppear { preview.loadIfNeeded() }
    }

    private func sizeText(_ bytes: Int64) -> String {
        guard preview.rawBytes > 0 else { return bytes.bytesText }
        return "\(bytes.bytesText) · \(Int((Double(bytes) / Double(preview.rawBytes) * 100).rounded()))%"
    }

    @ViewBuilder private func card(quality q: Int, title: String, size: String) -> some View {
        let selected = q != 0 && q == quality
        let level = preview.levels.first { $0.quality == q }
        VStack(alignment: .leading, spacing: 4) {
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .quaternaryLabelColor))
                if let level, let c = preview.crop(level, side: Self.cropPixels) {
                    Image(decorative: c, scale: 2).resizable().interpolation(.none).scaledToFill()
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                } else if preview.loading {
                    ProgressView().controlSize(.small)
                }
            }
            .aspectRatio(1, contentMode: .fit)
            .gesture(DragGesture().onChanged { v in
                if dragStart == nil { dragStart = preview.center }
                preview.pan(by: v.translation, side: CGFloat(Self.cropPixels), from: dragStart!)
            }.onEnded { _ in dragStart = nil })
            .accessibilityLabel("\(title) crop")
            Text(title).font(.system(size: 13, weight: .semibold))
            Text(size).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.08), lineWidth: selected ? 2 : 1))
        .contentShape(RoundedRectangle(cornerRadius: 12))
        .onTapGesture { if q != 0 { quality = q } }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(q == 0 ? [] : (selected ? [.isButton, .isSelected] : .isButton))
    }
}
