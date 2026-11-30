import SwiftUI
import AppKit

/// `--screenshots`: draws each screen in an off-screen window of this app and saves it as a PNG in
/// reports/screenshots. It draws the app's own views (`cacheDisplay`), so it needs no Screen Recording permission.
/// The gallery shows the real library's thumbnails (read-only); every run state is made up, with an in-memory
/// library, so nothing is converted or deleted.
@MainActor
enum Screenshots {
    nonisolated static var requested: Bool { CommandLine.arguments.contains("--screenshots") }

    static func run(outputDir: URL) async -> String {
        let out = outputDir.appendingPathComponent("screenshots")
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("rawmerger-shots-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        // Start from the real library cache so the scan is quick.
        try? FileManager.default.copyItem(at: AppPaths.root.appendingPathComponent("library-cache-v2.json"),
                                          to: tmp.appendingPathComponent("library-cache-v2.json"))
        let store = FakePhotoStore()
        GlassCapture.solid = true
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        let app = AppModel(store: store, root: tmp)
        await app.library.start()
        if !app.library.isAuthorized { app.library.show(sampleItems()) }
        var saved: [String] = []

        func shoot(_ name: String, size: CGSize = CGSize(width: 1280, height: 800), wait: Double = 0.6, titled: String? = nil, _ view: some View) async {
            if let url = await capture(view, size: size, wait: wait, title: titled, to: out.appendingPathComponent(name + ".png")) { saved.append(url.lastPathComponent) }
        }

        // M3 Gallery with a selection and the floating bar.
        let first = app.library.months.prefix(2).flatMap(\.items).prefix(40).map(\.id)
        app.selection.toggleGroup(Array(first))
        await shoot("1-gallery-selection", wait: 4, RootView(app: app))
        app.selection.clear()

        // M3 with the last-run banner.
        let fakeItems = (0..<412).map { AppSelfTest.item("f\($0)") }
        var unfinished = RunJournal(items: fakeItems, quality: 90)
        for i in 0..<188 { unfinished.items[i].step = .checked; unfinished.items[i].copyID = "c\(i)" }
        app.engine.show(unfinished)
        await shoot("2-gallery-last-run-banner", wait: 2, RootView(app: app))

        // M6 Progress: converting, checking, delete declined, empty Recently Deleted, done.
        app.showingRun = true
        await shoot("4-progress-converting", RunView(app: app).background(Color(nsColor: .windowBackgroundColor)))
        var j = unfinished
        for i in 0..<412 {
            j.items[i].copyID = "c\(i)"; j.items[i].copyBytes = 3_700_000
            j.items[i].step = i < 410 ? .checked : .failed
            j.items[i].secondCheckPassed = i < 410
        }
        j.phase = .checking
        app.engine.show(j, countdown: 252)
        await shoot("5-progress-checking", RunView(app: app).background(Color(nsColor: .windowBackgroundColor)))
        j.phase = .deleting; j.deleteDeclined = true
        app.engine.show(j)
        await shoot("6-progress-delete-declined", RunView(app: app).background(Color(nsColor: .windowBackgroundColor)))
        j.deleteDeclined = false; j.phase = .emptying
        for i in 0..<410 { j.items[i].originalDeleted = true }
        app.engine.show(j)
        await shoot("7-progress-empty-recently-deleted", RunView(app: app).background(Color(nsColor: .windowBackgroundColor)))
        j.phase = .done
        app.engine.show(j, finished: j)
        await shoot("8-progress-done", RunView(app: app).background(Color(nsColor: .windowBackgroundColor)))
        app.engine.show(nil)
        app.showingRun = false

        // M3 with kept photos greyed out.
        store.kept = Set(app.library.ordered.prefix(6).map(\.id))
        app.refreshKept()
        await shoot("13-gallery-kept", wait: 4, RootView(app: app))
        store.kept = nil
        app.refreshKept()

        // M3's keep album sheet: no album yet, then an album to fill.
        for (n, kept) in [("11-keep-album-ask", nil), ("12-keep-album-fill", Set<String>())] as [(String, Set<String>?)] {
            store.kept = kept
            app.refreshKept()
            await shoot(n, size: CGSize(width: 520, height: 300), titled: "RAW Merger", KeepAlbumSheet(app: app).background(Color(nsColor: .windowBackgroundColor)))
        }
        store.kept = nil

        // M3 without Photos access.
        app.library.show([], authorized: false)
        await shoot("3-gallery-no-access", RootView(app: app))

        // M12 Settings, from a render-test sample.
        let preview = QualityPreview(library: app.library, store: store, cache: tmp)
        if let raw = AppSelfTest.sampleFiles(LaunchArgs.outputDir).raw,
           let levels = try? await Task.detached(operation: { try QualityPreview.render(raw, dir: tmp) }).value {
            let rawBytes = ((try? FileManager.default.attributesOfItem(atPath: raw.path)[.size]) as? NSNumber)?.int64Value ?? 0
            preview.show(levels, rawBytes: rawBytes)
        }
        await shoot("9-settings", size: CGSize(width: 720, height: 300), titled: "Settings", SettingsView(preview: preview).background(Color(nsColor: .windowBackgroundColor)))

        // Test lab (Window menu), reading the real test album; no run.
        let lab = TestLabModel(app: app)
        lab.refresh()
        lab.note("Screenshot: nothing started.")
        await shoot("10-test-lab", size: CGSize(width: 1100, height: 760), wait: 1.5, titled: "Test Lab", TestLabView(lab: lab).background(Color(nsColor: .windowBackgroundColor)))

        try? FileManager.default.removeItem(at: tmp)
        return "saved \(saved.count): " + saved.joined(separator: ", ")
    }

    static func sampleItems() -> [LibraryItem] {
        (0..<60).map { AppSelfTest.item("s\($0)", date: Date().addingTimeInterval(Double(-$0) * 86400 * 2)) }
    }

    /// Hosts the view in a borderless-looking titled window off screen and draws it, window controls included.
    static func capture(_ view: some View, size: CGSize, wait: Double, title: String? = nil, to url: URL) async -> URL? {
        let w = NSWindow(contentRect: CGRect(origin: CGPoint(x: -20000, y: -20000), size: size),
                         styleMask: title == nil ? [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView] : [.titled, .closable],
                         backing: .buffered, defer: false)
        if let title { w.title = title } else {
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
        }
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: view.frame(width: size.width, height: size.height).environment(\.controlActiveState, .key))
        w.setFrameOrigin(CGPoint(x: -20000, y: -20000))
        w.makeKeyAndOrderFront(nil)
        try? await Task.sleep(for: .seconds(wait))
        guard let frameView = w.contentView?.superview else { w.close(); return nil }
        frameView.layoutSubtreeIfNeeded()
        let bounds = frameView.bounds
        guard let rep = frameView.bitmapImageRepForCachingDisplay(in: bounds) else { w.close(); return nil }
        frameView.cacheDisplay(in: bounds, to: rep)
        w.close()
        guard let png = rep.representation(using: .png, properties: [:]) else { return nil }
        try? png.write(to: url)
        return url
    }
}
