import SwiftUI
import Photos

/// M3 Gallery (S2, S8): every photo with a RAW, newest first by month, edge to edge, no toolbar. Floating on top:
/// the selection bar and the banner.
struct GalleryView: View {
    @ObservedObject var app: AppModel

    var body: some View {
        let library = app.library
        ZStack {
            if !library.isAuthorized {
                NoAccessView(app: app)
            } else if library.months.isEmpty {
                VStack(spacing: 10) {
                    if library.isScanning || !library.hasScanned {
                        ProgressView(value: library.progress).frame(width: 220)
                        Text("Finding photos with a RAW…").foregroundStyle(.secondary)
                    } else {
                        Text("No photos with a RAW.").foregroundStyle(.secondary)
                    }
                }
            } else {
                PhotoGrid(app: app, topInset: app.engine.needsBanner || app.nextDay.problem != nil || app.notice != nil ? 62 : 8)
            }
            ScrollEdgeBlur()
            VStack {
                Banner(app: app).padding(.top, 10)
                Spacer()
                if library.isFirstLoad && library.isScanning && !library.months.isEmpty {
                    StillLoading(progress: library.progress).padding(.bottom, app.selection.count > 0 ? 8 : 24)
                }
                if app.selection.count > 0 { SelectionBar(app: app).padding(.bottom, 24) }
            }
        }
        .ignoresSafeArea(edges: .top)
        .sheet(isPresented: Binding(get: { app.keepPrompt != nil }, set: { if !$0 { app.closeKeepPrompt() } })) { KeepAlbumSheet(app: app) }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            if app.keepPrompt != nil { app.refreshKept() }
        }
        .alert(app.alert ?? "", isPresented: Binding(get: { app.alert != nil }, set: { if !$0 { app.alert = nil } })) {
            Button("Open Photos") { AppModel.openPhotos() }
            Button("OK", role: .cancel) {}
        }
    }
}

/// While the first scan is still finding photos: a small floating line instead of a full-screen loader, so the
/// photos found so far can be browsed and picked.
struct StillLoading: View {
    let progress: Double
    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text("Finding more photos with a RAW… \(Int(progress * 100))%")
                .font(.system(size: 12)).foregroundStyle(.secondary).monospacedDigit()
        }
        .padding(.horizontal, 14)
        .frame(height: 32)
        .floatingGlass(Capsule())
        .accessibilityElement(children: .combine)
    }
}

/// No Photos access: one line and Allow access (S2 #3).
struct NoAccessView: View {
    @ObservedObject var app: AppModel
    var body: some View {
        VStack(spacing: 16) {
            Text("RAW Merger needs access to your photos to find RAWs.")
                .font(.title3).foregroundStyle(.secondary)
            Button("Allow access") { Task { await app.library.requestAccess() } }.prominentAction()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct PhotoGrid: View {
    @ObservedObject var app: AppModel
    var topInset: CGFloat
    @FocusState private var focused: Bool
    @State private var columns = 10

    static let spacing: CGFloat = 3
    static let minTile: CGFloat = 118

    var body: some View {
        GeometryReader { geo in
            let cols = max(3, Int((geo.size.width - 24 + Self.spacing) / (Self.minTile + Self.spacing)))
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(app.library.months.enumerated()), id: \.element.id) { mIndex, month in
                            MonthSection(app: app, month: month, offset: offset(of: mIndex), columns: cols,
                                         leadingInset: mIndex == 0 && topInset < 20 ? 72 : 4)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.top, topInset)
                    .padding(.bottom, 110)
                }
                .focusable()
                .focusEffectDisabled()
                .focused($focused)
                .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow, .space]) { press in
                    handle(press, columns: cols, proxy: proxy)
                }
                .onAppear { focused = true; columns = cols }
                .onChange(of: cols) { columns = $1 }
            }
        }
    }

    private func offset(of month: Int) -> Int {
        app.library.months.prefix(month).reduce(0) { $0 + $1.items.count }
    }

    private func handle(_ press: KeyPress, columns: Int, proxy: ScrollViewProxy) -> KeyPress.Result {
        let order = app.order
        guard !order.isEmpty else { return .ignored }
        if press.key == .space {
            app.selection.toggleFocused(in: order)
            return .handled
        }
        let dir: GridNavigation.Direction
        switch press.key {
        case .leftArrow: dir = .left
        case .rightArrow: dir = .right
        case .upArrow: dir = .up
        default: dir = .down
        }
        let from = app.selection.focus ?? -1
        let to = from < 0 ? 0 : GridNavigation.target(from: from, dir, monthSizes: app.library.months.map(\.items.count), columns: columns)
        app.selection.move(to: to, in: order, shift: press.modifiers.contains(.shift))
        withAnimation(.easeOut(duration: 0.15)) { proxy.scrollTo(order[to]) }
        return .handled
    }
}

struct MonthSection: View {
    @ObservedObject var app: AppModel
    let month: MonthGroup
    let offset: Int
    let columns: Int
    let leadingInset: CGFloat

    var body: some View {
        let ids = month.items.map(\.id).filter { !app.kept.contains($0) }
        let all = app.selection.allSelected(ids)
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(month.title).font(.headline)
                Spacer()
                Button(all ? "Deselect" : "Select") { app.selection.toggleGroup(ids) }
                    .buttonStyle(.link)
                    .disabled(ids.isEmpty)
                    .accessibilityLabel("\(all ? "Deselect" : "Select") \(month.title)")
            }
            .padding(.leading, leadingInset)
            .padding(.trailing, 4)
            .padding(.top, 8)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: PhotoGrid.spacing), count: columns),
                      spacing: PhotoGrid.spacing) {
                ForEach(Array(month.items.enumerated()), id: \.element.id) { i, item in
                    let index = offset + i
                    Tile(item: item, selected: app.selection.contains(item.id), kept: app.kept.contains(item.id), focused: app.selection.focus == index)
                        .id(item.id)
                        .onTapGesture {
                            app.selection.click(index, in: app.order, shift: NSEvent.modifierFlags.contains(.shift))
                        }
                }
            }
        }
        .padding(.bottom, 12)
    }
}

struct Tile: View {
    let item: LibraryItem
    let selected: Bool
    let kept: Bool
    let focused: Bool
    @State private var image: NSImage?

    var body: some View {
        Color(nsColor: .quaternaryLabelColor)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image { Image(nsImage: image).resizable().scaledToFill() }
            }
            .clipped()
            .saturation(kept ? 0 : 1)
            .opacity(kept ? 0.4 : 1)
            .overlay(alignment: .bottomLeading) {
                if kept {
                    Text("Kept").font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 7).padding(.vertical, 3)
                        .background(Color(nsColor: .windowBackgroundColor), in: Capsule())
                        .padding(6)
                        .accessibilityHidden(true)
                }
            }
            .overlay {
                if selected {
                    Rectangle().strokeBorder(Color.accentColor, lineWidth: 3)
                } else if focused {
                    Rectangle().strokeBorder(Color.accentColor.opacity(0.6), lineWidth: 2)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if selected {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 20))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Color.accentColor)
                        .background(Circle().fill(.white).padding(2))
                        .padding(6)
                }
            }
            .contentShape(Rectangle())
            .accessibilityElement()
            .accessibilityLabel(accessibilityText)
            .accessibilityHint(kept ? "Kept: it is in the album \(KeepAlbum.title)" : "")
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .task(id: item.id) { image = await Thumbnails.shared.image(for: item.id) }
    }

    private var accessibilityText: String {
        let kind = item.kind == .pair ? "RAW and JPEG" : "RAW"
        let date = item.date.map { DateFormatter.localizedString(from: $0, dateStyle: .medium, timeStyle: .short) } ?? "no date"
        return "Photo, \(kind), \(date)\(item.hasEdits ? ", edited" : "")"
    }
}

/// Square thumbnails from Photos' own cache.
@MainActor
final class Thumbnails {
    static let shared = Thumbnails()
    private let manager = PHCachingImageManager()
    private var assets: [String: PHAsset] = [:]
    static let pixelSize = CGSize(width: 320, height: 320)

    func image(for id: String) async -> NSImage? {
        let asset: PHAsset
        if let a = assets[id] { asset = a } else {
            let o = PHFetchOptions(); o.includeHiddenAssets = true
            guard let a = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: o).firstObject else { return nil }
            assets[id] = a; asset = a
        }
        return await withCheckedContinuation { cont in
            let o = PHImageRequestOptions()
            o.deliveryMode = .highQualityFormat
            o.resizeMode = .fast
            o.isNetworkAccessAllowed = true
            manager.requestImage(for: asset, targetSize: Self.pixelSize, contentMode: .aspectFill, options: o) { img, _ in
                cont.resume(returning: img)
            }
        }
    }
}

/// The floating bar (S2 #5–7): "N selected", the space freed, the space needed on the way, and Convert.
struct SelectionBar: View {
    @ObservedObject var app: AppModel

    var body: some View {
        let bar = app.bar()
        let s = bar.summary
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 1) {
                (Text("\(s.count) selected").bold() + Text(" · frees about \(max(s.freed, 0).bytesText)"))
                    .font(.system(size: 13))
                if let reason = bar.blocked {
                    Text(reason).font(.system(size: 11)).foregroundStyle(.orange)
                } else {
                    Text("Needs \(s.iCloudNeeded.bytesText) in iCloud and \(s.macNeeded.bytesText) on this Mac until you’re done")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
            }
            .fixedSize()
            Button("Convert") { app.convert() }
                .prominentAction()
                .disabled(bar.blocked != nil)
        }
        .padding(.leading, 20)
        .padding(.trailing, 8)
        .padding(.vertical, 8)
        .floatingGlass(Capsule())
    }
}

/// The banner on top of the gallery: an unfinished run (S4 #8), a next-day problem (S7 #2), or a one-time notice.
struct Banner: View {
    @ObservedObject var app: AppModel
    @State private var working = false

    var body: some View {
        if let j = app.engine.journal, app.engine.needsBanner, !app.showingRun {
            row(icon: "exclamationmark.triangle", text: Text("Last run didn’t finish. ").bold() + Text(detail(j))) {
                Button("Undo…") { working = true; Task { await app.undoRun(); working = false } }
                    .secondaryAction().controlSize(.regular).disabled(working)
                Button("Resume") { app.resumeRun() }.prominentAction().controlSize(.regular).disabled(working)
            }
        } else if let p = app.nextDay.problem {
            row(icon: "exclamationmark.triangle", text: Text("Yesterday’s run needs a look. ").bold() + Text(p.summary + ".")) {
                Button("OK") { app.nextDay.dismiss() }.secondaryAction().controlSize(.regular)
                if !p.originalsBack.isEmpty {
                    Button("Delete \(p.originalsBack.count) again") {
                        Task { _ = await app.nextDay.deleteOriginalsAgain(store: app.store) }
                    }.prominentAction().controlSize(.regular)
                }
            }
        } else if let n = app.notice {
            row(icon: "checkmark.circle", text: Text(n)) {
                Button("OK") { app.notice = nil }.secondaryAction().controlSize(.regular)
            }
        }
    }

    private func detail(_ j: RunJournal) -> String {
        switch j.phase {
        case .converting: return "\(j.converted) of \(j.total) converted. Originals untouched."
        case .checking: return "All converted, not yet checked. Originals untouched."
        case .deleting: return "\(j.deletable.count) checked. Originals not deleted yet."
        case .emptying: return "\(j.deletedOriginals.count) originals are in Recently Deleted."
        case .done: return ""
        }
    }

    private func row<B: View>(icon: String, text: Text, @ViewBuilder buttons: () -> B) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(.orange).accessibilityHidden(true)
            text.font(.system(size: 13)).lineLimit(1)
            buttons()
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .frame(height: 44)
        .floatingGlass(Capsule())
        .accessibilityElement(children: .contain)
    }
}
