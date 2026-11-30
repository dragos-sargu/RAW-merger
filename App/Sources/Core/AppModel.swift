import Foundation
import Combine
import AppKit

/// Where things live on disk: ~/Library/Application Support/RAW Merger.
enum AppPaths {
    static var root: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("RAW Merger")
    }
}

/// The app's state: the library, the selection, the run, the next-day check, and which screen shows.
@MainActor
final class AppModel: ObservableObject {
    let library: LibraryIndex
    let engine: RunEngine
    let nextDay: NextDayStore
    let store: PhotoStore

    @Published var selection = Selection()
    /// M6 Progress instead of M3 Gallery.
    @Published var showingRun = false
    /// A one-time line in the banner, such as after Undo.
    @Published var notice: String?
    /// An alert after Undo… couldn't go ahead.
    @Published var alert: String?

    private var bag: Set<AnyCancellable> = []

    init(store: PhotoStore, root: URL) {
        self.store = store
        library = LibraryIndex(cacheURL: root.appendingPathComponent("library-cache-v2.json"))
        nextDay = NextDayStore(url: root.appendingPathComponent("next-day-checks.json"))
        engine = RunEngine(store: store, journals: JournalStore(url: root.appendingPathComponent("run-journal.json")),
                           workRoot: root.appendingPathComponent("Backup"), nextDay: nextDay)
        for p in [library.objectWillChange, engine.objectWillChange, nextDay.objectWillChange] {
            p.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        }
        library.$isScanning.removeDuplicates().sink { [weak self] scanning in
            guard !scanning else { return }
            Task { @MainActor in self?.libraryDidFinishScan() }
        }.store(in: &bag)
        library.$months.sink { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.selection.keepOnly(Set(self.library.ordered.map(\.id)))
            }
        }.store(in: &bag)
    }

    /// The quality setting (0009), 90 by default.
    static var quality: Int {
        get { (UserDefaults.standard.object(forKey: "quality") as? Int) ?? 90 }
        set { UserDefaults.standard.set(newValue, forKey: "quality") }
    }

    func launch() async {
        await library.start()
        nextDay.runDue(store: store)
    }

    var order: [String] { library.ordered.map(\.id) }
    var selectedItems: [LibraryItem] { library.ordered.filter { selection.contains($0.id) } }

    // MARK: - The floating bar (S2 #5–7)

    struct Bar: Equatable {
        var summary: SpaceEstimate.Summary
        /// Why Convert can't start, in one line; nil when it can.
        var blocked: String?
    }

    func bar(macFree: Int64? = SpaceEstimate.macFreeBytes()) -> Bar {
        let s = SpaceEstimate.summary(selectedItems, quality: Self.quality)
        var blocked: String?
        if engine.journal != nil {
            blocked = "Finish or undo the last run first"
        } else if !library.sharedLibraryKnown {
            blocked = "This Mac doesn't say which photos are in the Shared Library, so converting is off"
        } else if s.count > SpaceEstimate.maxPerRun {
            blocked = "Up to \(SpaceEstimate.maxPerRun) at a time"
        } else if let free = macFree, free < s.macNeeded {
            blocked = "Needs \(s.macNeeded.bytesText) free on this Mac; \(free.bytesText) is free"
        }
        return Bar(summary: s, blocked: blocked)
    }

    func convert() {
        guard bar().blocked == nil else { return }
        engine.checkDelay = 300            // the Test lab may have shortened it
        engine.quitAfterNextCopy = false
        engine.start(selectedItems, quality: Self.quality)
        selection.clear()
        notice = nil
        showingRun = true
    }

    // MARK: - The banner (S4 #8–9, S7 #2)

    func resumeRun() {
        notice = nil
        showingRun = true
        engine.resume()
    }

    func undoRun() async {
        switch await engine.undo() {
        case .undone(let n):
            notice = n == 0 ? "Undone. Nothing had been converted yet."
                : "Undone. \(n) \(n == 1 ? "copy is" : "copies are") in Recently Deleted, the newest items there."
            await library.scan()
        case .needsRecovery(let n):
            alert = "First recover the \(n) \(n == 1 ? "original" : "originals") from Recently Deleted in Photos. Then Undo deletes the copies."
        case .declined:
            break
        case .failed(let msg):
            alert = msg
        }
    }

    func doneWithRun() {
        engine.finish()
        showingRun = false
        Task { await library.scan() }
    }

    // MARK: - Share from Photos (0013)

    /// Photos shared while the library was still being read: matched again once the scan finishes.
    private var pendingShare: [SharedPhoto]?

    /// rawmerger://share from the Share extension: select the originals in the gallery. Nothing is converted until
    /// the owner presses Convert (0004, 0013).
    func handleShare(_ url: URL) {
        guard let photos = SharePayload.photos(from: url) else { return }
        try? FileManager.default.createDirectory(at: LaunchArgs.outputDir, withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try? enc.encode(photos).write(to: LaunchArgs.outputDir.appendingPathComponent("share-last.json"))
        if library.isScanning || !library.hasScanned { pendingShare = photos }
        applyShare(photos)
    }

    /// Called when a scan finishes.
    func libraryDidFinishScan() {
        if let p = pendingShare { pendingShare = nil; applyShare(p) }
    }

    private func applyShare(_ photos: [SharedPhoto]) {
        let r = ShareMatcher.match(photos, in: library.ordered)
        selection.clear()
        selection.toggleGroup(r.matched)
        if !showingRun { showingRun = engine.journal != nil && engine.isDriving }
        var text = "Selected \(r.matched.count) of \(photos.count) \(photos.count == 1 ? "photo" : "photos") from Photos."
        let left = r.notFound + r.ambiguous
        if left > 0 {
            text += " \(left) couldn't be matched (no RAW, in the Shared Library, or not found)."
            if pendingShare != nil { text += " Still reading the library…" }
        }
        notice = text
        NSApp.activate(ignoringOtherApps: true)
    }

    static func openPhotos() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Photos") {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }
}
