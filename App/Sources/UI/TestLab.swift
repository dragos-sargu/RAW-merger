import SwiftUI
import Photos

/// The Test lab (Window ▸ Test Lab, ⌥⌘L): runs each scenario by hand on the photos in the test album only, and shows
/// the state of every photo after each step so it can be compared with what Photos shows. A development tool, like
/// the PoC tabs (0004 item 5: tests touch only the test album, and deletes are buttons the owner clicks). The PoC
/// validation tabs live here too.
@MainActor
final class TestLabModel: ObservableObject {
    static let albumName = LabModel.albumName   // "RAW-merger Test", the PoC's test album

    struct Row: Identifiable {
        let id: String
        let name: String
        let kind: String
        let original: String
        let step: String
        let copy: String
        let checks: String
        let ok: Bool?
    }

    @Published private(set) var albumFound = false
    @Published private(set) var items: [LibraryItem] = []
    @Published private(set) var skippedShared = 0
    @Published private(set) var rows: [Row] = []
    @Published private(set) var log: [String] = []
    @Published var skipWait = true

    let app: AppModel
    init(app: AppModel) { self.app = app }

    var engine: RunEngine { app.engine }
    var runIsLab: Bool { engine.journal.map { j in Set(j.items.map(\.originalID)).isSubset(of: Set(items.map(\.id))) } ?? false }

    // MARK: - Reading the test album

    private func album() -> PHAssetCollection? {
        let o = PHFetchOptions(); o.predicate = NSPredicate(format: "title == %@", Self.albumName)
        return PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: o).firstObject
    }

    func refresh() {
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else { albumFound = false; return }
        let a = album()
        albumFound = a != nil
        var found: [LibraryItem] = []
        var shared = 0
        if let a {
            let o = PHFetchOptions(); o.includeHiddenAssets = true
            PHAsset.fetchAssets(in: a, options: o).enumerateObjects { asset, _, _ in
                guard let item = LibraryIndex.makeItem(asset, shared: PrivatePhotos.isInSharedLibrary(asset)) else { return }
                if item.isShared == true { shared += 1 } else { found.append(item) }
            }
        }
        // Photos still in the run (their originals may have left the album by now) stay listed.
        let inRun = engine.journal?.items.map(\.originalID) ?? []
        let ids = Set(found.map(\.id))
        let extra = PHAsset.fetchAssets(withLocalIdentifiers: inRun.filter { !ids.contains($0) }, options: nil)
        extra.enumerateObjects { asset, _, _ in
            if let item = LibraryIndex.makeItem(asset, shared: false) { found.append(item) }
        }
        items = found.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
        skippedShared = shared
        rows = makeRows()
    }

    // MARK: - The state of each photo, as Photos has it now

    private func makeRows() -> [Row] {
        var rows: [Row] = []
        let journalItems = engine.journal?.items ?? engine.finished?.items ?? []
        let byID = Dictionary(journalItems.map { ($0.originalID, $0) }, uniquingKeysWith: { a, _ in a })
        var ids = items.map(\.id)
        for j in journalItems where !ids.contains(j.originalID) { ids.append(j.originalID) }
        let presence = PrivatePhotos.presence(of: ids + journalItems.compactMap(\.copyID))
        let converted = ConvertedAlbum.find()
        for id in ids {
            let j = byID[id]
            let item = items.first { $0.id == id }
            let name = j?.rawFilename ?? item?.rawFilename ?? id
            let kind = (item?.kind ?? j?.kind) == .pair ? "Pair" : "RAW-only"
            let orig = Self.describe(id, presence[id])
            var copy = "–"
            var checks = ""
            var ok: Bool?
            if let cid = j?.copyID {
                copy = Self.describe(cid, presence[cid])
                if presence[cid] == .inLibrary {
                    let problems = PhotoKitStore().check(copyID: cid, against: id)
                    let inConverted = converted.map { c in Self.albums(cid).contains(c.localIdentifier) } ?? false
                    if presence[id] == .inLibrary {
                        checks = problems.isEmpty ? "Date, favourite, albums, no RAW: OK" : problems.joined(separator: "; ")
                        ok = problems.isEmpty
                    } else {
                        checks = (inConverted ? "In “\(ConvertedAlbum.title)”" : "Not in the converted album") + (copyHasRAW(cid) ? "; RAW came back" : "; no RAW")
                        ok = inConverted && !copyHasRAW(cid)
                    }
                }
            }
            var step = j.map { Self.stepText($0) } ?? "not in a run"
            if item?.hasEdits == true { step += " · edited" }
            if item?.isShared == true { step += " · Shared Library" }
            rows.append(Row(id: id, name: name, kind: kind, original: orig, step: step, copy: copy, checks: checks, ok: ok))
        }
        return rows
    }

    private func copyHasRAW(_ id: String) -> Bool { PhotoKitStore().hasRAW(id) }

    private static func albums(_ id: String) -> Set<String> {
        guard let a = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return [] }
        var s = Set<String>()
        PHAssetCollection.fetchAssetCollectionsContaining(a, with: .album, options: nil).enumerateObjects { c, _, _ in s.insert(c.localIdentifier) }
        return s
    }

    /// "In library · RAW + JPEG, favourite", "In Recently Deleted", "Gone".
    private static func describe(_ id: String, _ p: PrivatePhotos.Presence?) -> String {
        switch p {
        case .recentlyDeleted: return "In Recently Deleted"
        case .gone: return "Gone (deleted for good)"
        case .goneOrRecentlyDeleted: return "Deleted (Recently Deleted or for good)"
        case .inLibrary, nil:
            let o = PHFetchOptions(); o.includeHiddenAssets = true
            guard let a = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: o).firstObject else { return "Not found" }
            let res = PHAssetResource.assetResources(for: a).filter(ResourceKinds.isImageOriginal)
            let kinds = res.map { r -> String in
                ResourceKinds.isRAW(r) ? "RAW" : ((r.originalFilename as NSString).pathExtension.uppercased())
            }
            var s = "In library · " + kinds.joined(separator: " + ")
            if a.isFavorite { s += " · ★" }
            if a.isHidden { s += " · hidden" }
            return s
        }
    }

    private static func stepText(_ j: RunJournal.Item) -> String {
        switch j.step {
        case .pending: return "Waiting"
        case .backingUp: return "Backing up the RAW"
        case .backedUp: return "RAW backed up"
        case .rendered: return "HEIC made, not in Photos yet"
        case .creating: return "Adding to Photos"
        case .created: return "Copy in Photos, not checked"
        case .checked: return j.originalDeleted ? "Original deleted" : (j.secondCheckPassed ? "Checked twice" : "Checked once")
        case .failed: return "Skipped: " + (j.failure ?? "")
        }
    }

    // MARK: - Scenarios

    func note(_ s: String) {
        let t = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .medium)
        log.insert("\(t)  \(s)", at: 0)
    }

    /// Like the gallery's bar: one run at a time, up to 500, and only when the Shared Library flag is known (0006).
    var canStart: Bool {
        engine.journal == nil && !items.isEmpty && items.count <= SpaceEstimate.maxPerRun && items.allSatisfy { $0.isShared == false }
    }

    /// Starts a real run on the test album's photos. Step by step stops after each photo and before each step.
    func start(stepByStep: Bool, quitAfterFirstCopy: Bool = false) {
        refresh()
        guard canStart else { return }
        engine.checkDelay = skipWait ? 5 : 300
        engine.quitAfterNextCopy = quitAfterFirstCopy
        app.notice = nil
        engine.start(items, quality: AppModel.quality, stepMode: stepByStep)
        app.showingRun = true
        note("Started a run on \(items.count) test photos\(stepByStep ? ", step by step" : "")\(quitAfterFirstCopy ? "; the app quits after the first copy" : "").")
        watch()
    }

    func next() {
        engine.checkDelay = skipWait ? 5 : 300
        note("Next step.")
        app.resumeRun()
        watch()
    }

    func pause() { engine.pause(); note("Pause: stops after the photo being converted.") }

    func undo() async {
        note("Undo…")
        await app.undoRun()
        note(app.notice ?? app.alert ?? "Undo cancelled.")
        refresh()
    }

    func confirmEmptied() {
        engine.confirmEmptied()
        note(engine.emptyMessage ?? "Recently Deleted checked: the originals are gone.")
        refresh()
    }

    func nextDayCheckNow() {
        app.nextDay.runDue(store: app.store, now: .distantFuture, notify: false)
        note(app.nextDay.problem.map { "Next-day check: \($0.summary)." } ?? "Next-day check: all well (or nothing to check).")
    }

    /// Refreshes the table while the run moves, and once more when it stops.
    private func watch() {
        Task {
            try? await Task.sleep(for: .milliseconds(300))
            while engine.isDriving {
                refresh()
                try? await Task.sleep(for: .seconds(2))
            }
            refresh()
            if let s = engine.stoppedAt { note(s) }
        }
    }

    /// What to look for in Photos right now.
    var lookFor: String {
        guard let j = engine.finished ?? engine.journal else {
            return "Put a few photos in the album “\(Self.albumName)” in Photos: pairs, RAW-only, an edited one, a favourite, one in another album. Then start a run."
        }
        switch j.phase {
        case .converting:
            return "Each converted photo has a new copy next to its original, with the same date: one HEIC, no RAW (Info ▸ the file name ends in .HEIC). It is in “\(ConvertedAlbum.title)” and in the original's albums, a favourite if the original is. The original still has its RAW and JPEG."
        case .checking:
            return "Nothing changes in Photos. The app looks at the copies again after the wait, in case Photos re-links a RAW. No copy should show a RAW."
        case .deleting:
            return j.deleteDeclined ? "Nothing was deleted: the originals are still in the library. Press Next step to get macOS's dialog again."
                : "macOS asks to delete \(j.deletable.count) photos. After Delete, the originals are the newest items in Recently Deleted."
        case .emptying:
            return "In Photos ▸ Recently Deleted, the newest \(j.deletedOriginals.count) items are the originals. Delete them there, then press I've deleted them."
        case .done:
            return "The originals are gone; the copies stay in the library and in “\(ConvertedAlbum.title)”. Press Done in the main window, then Run next-day check now to test S7."
        }
    }
}

struct TestLabView: View {
    @ObservedObject var lab: TestLabModel
    @ObservedObject var engine: RunEngine

    init(lab: TestLabModel) {
        self.lab = lab
        self.engine = lab.app.engine
    }

    var body: some View {
        TabView {
            scenarios.tabItem { Text("Scenarios") }
            PoCRoot().tabItem { Text("PoC validation") }
        }
        .frame(minWidth: 980, minHeight: 640)
    }

    private var scenarios: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Only photos in the album “\(TestLabModel.albumName)” are used. Every delete is macOS's dialog, which you confirm.")
                .foregroundStyle(.secondary)
            if !lab.albumFound {
                Text("No album “\(TestLabModel.albumName)” found. Make it in Photos, add a few photos, then Refresh.").foregroundStyle(.orange)
            } else {
                Text("\(lab.items.count) photos with a RAW in the test album" + (lab.skippedShared > 0 ? "; \(lab.skippedShared) Shared Library photos skipped" : "") + ". Quality \(AppModel.quality).")
            }
            GroupBox("Run") {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Button("Start step by step") { lab.start(stepByStep: true) }.disabled(!lab.canStart)
                        Button("Start, all at once") { lab.start(stepByStep: false) }.disabled(!lab.canStart)
                        Button("Next step") { lab.next() }.buttonStyle(.borderedProminent)
                            .disabled(engine.journal == nil || engine.isDriving || engine.finished != nil)
                        Button("Pause") { lab.pause() }.disabled(!engine.isDriving)
                        Toggle("Skip the 5-minute wait", isOn: $lab.skipWait)
                    }
                    HStack {
                        Button("Start and quit after the first copy (power cut)") { lab.start(stepByStep: true, quitAfterFirstCopy: true) }
                            .disabled(!lab.canStart)
                            .help("The app quits right after adding the first copy, before writing it down. Reopen it: the banner offers Resume, which must find that copy instead of making a second one.")
                        Button("Undo…") { Task { await lab.undo() } }.disabled(engine.journal == nil || engine.isDriving)
                        Button("I’ve deleted them") { lab.confirmEmptied() }.disabled(engine.journal?.phase != .emptying)
                        Button("Run next-day check now") { lab.nextDayCheckNow() }
                        Button("Open Photos") { AppModel.openPhotos() }
                        Spacer()
                        Button("Refresh") { lab.refresh() }
                    }
                }
                .padding(4)
            }
            GroupBox("Now") {
                VStack(alignment: .leading, spacing: 6) {
                    if let j = engine.finished ?? engine.journal {
                        Text("Step: \(phaseName(j))\(j.paused ? " · stopped" : "")\(engine.isDriving ? " · running" : "") · \(j.processed) of \(j.total) done, \(j.skipped) skipped")
                            .bold()
                    }
                    if let s = engine.stoppedAt { Text(s) }
                    Text("Look in Photos: ").bold() + Text(lab.lookFor)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }
            Table(lab.rows) {
                TableColumn("") { r in Text(r.ok.map { $0 ? "✓" : "✗" } ?? "").foregroundStyle(r.ok == false ? .red : .green) }.width(16)
                TableColumn("Photo", value: \.name).width(min: 110, ideal: 130)
                TableColumn("Kind", value: \.kind).width(80)
                TableColumn("Original", value: \.original).width(min: 150, ideal: 200)
                TableColumn("Step", value: \.step).width(min: 120, ideal: 160)
                TableColumn("Copy", value: \.copy).width(min: 120, ideal: 160)
                TableColumn("Check", value: \.checks)
            }
            .frame(minHeight: 180)
            Text("Log").font(.headline)
            ScrollView {
                Text(lab.log.joined(separator: "\n")).font(.system(.caption, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }
            .frame(height: 90)
        }
        .padding(16)
        .onAppear { lab.refresh() }
    }

    private func phaseName(_ j: RunJournal) -> String {
        switch j.phase {
        case .converting: return "1 Convert"
        case .checking: return "2 Check"
        case .deleting: return "3 Delete originals"
        case .emptying: return "4 Empty Recently Deleted"
        case .done: return "Done"
        }
    }
}
