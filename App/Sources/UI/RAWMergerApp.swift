import SwiftUI
import Photos

@main
struct RAWMergerApp: App {
    @NSApplicationDelegateAdaptor(HeadlessDelegate.self) private var headless
    @StateObject private var app: AppModel
    @StateObject private var preview: QualityPreview
    @StateObject private var lab: TestLabModel

    init() {
        // Checks and the PoC never use the real run's journal, so they can't touch a run going on in another copy
        // of the app.
        let root = (HeadlessDelegate.requested || LaunchArgs.pocMode)
            ? FileManager.default.temporaryDirectory.appendingPathComponent("rawmerger-headless-\(UUID().uuidString)")
            : AppPaths.root
        let app = AppModel(store: PhotoKitStore(), root: root)
        _app = StateObject(wrappedValue: app)
        _lab = StateObject(wrappedValue: TestLabModel(app: app))
        _preview = StateObject(wrappedValue: QualityPreview(library: app.library, store: app.store,
                                                            cache: root.appendingPathComponent("Cache")))
    }

    var body: some Scene {
        WindowGroup("RAW Merger") {
            if LaunchArgs.pocMode {
                PoCRoot().frame(minWidth: 820, minHeight: 560)
            } else if HeadlessDelegate.requested {
                Text("Running checks…").padding(40)
            } else {
                RootView(app: app)
                    .frame(minWidth: 720, minHeight: 480)
                    .task { await app.launch() }
                    .onOpenURL { app.handleShare($0) }   // Photos ▸ Share ▸ RAW Merger (0013)
            }
        }
        .handlesExternalEvents(matching: ["share"])
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1280, height: 800)

        Settings {
            SettingsView(preview: preview)
        }

        // Development tool, tucked in the Window menu: manual scenarios on the test album, and the PoC tabs.
        Window("Test Lab", id: "test-lab") {
            TestLabView(lab: lab)
        }
        .keyboardShortcut("l", modifiers: [.command, .option])
        .defaultSize(width: 1100, height: 760)
    }
}

/// M3 Gallery, or M6 Progress while a run is on screen.
struct RootView: View {
    @ObservedObject var app: AppModel

    var body: some View {
        Group {
            if app.showingRun && (app.engine.journal != nil || app.engine.finished != nil) {
                RunView(app: app)
            } else {
                GalleryView(app: app)
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
        .onReceive(Timer.publish(every: 3600, on: .main, in: .common).autoconnect()) { _ in
            app.nextDay.runDue(store: app.store)   // S7: about a day after a run
        }
    }
}

/// Runs `--app-selftest`, `--screenshots` or `--lab-verify` as soon as the app has launched, whether or not a window opens, writes
/// the results to the reports folder, then quits.
final class HeadlessDelegate: NSObject, NSApplicationDelegate {
    static var requested: Bool { AppSelfTest.requested || Screenshots.requested || LaunchArgs.labVerify || scanTiming || renderTiming }
    static var renderTiming: Bool { CommandLine.arguments.contains("--render-timing") }

    /// `--render-timing` (files only, never Photos): renders the render-test RAWs to HEIC 90 one at a time and three
    /// at a time. Results: reports/render-timing.txt.
    @MainActor static func timeRender(outputDir: URL) async {
        let root = outputDir.appendingPathComponent("render-lab")
        let raws = ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []).compactMap { d in
            ((try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []).first { $0.lastPathComponent.hasPrefix("original.") }
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("rawmerger-timing-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        var lines = ["\(raws.count) RAWs"]
        let t1 = Date()
        for (i, r) in raws.enumerated() {
            let t = Date(); try? Renderer.renderRAW(r, quality: 90, to: tmp.appendingPathComponent("s\(i).heic"))
            lines.append(String(format: "  %@: %.2f s", r.deletingLastPathComponent().lastPathComponent, Date().timeIntervalSince(t)))
        }
        let serial = Date().timeIntervalSince(t1)
        let t2 = Date()
        let width = RunEngine.lookahead
        await withTaskGroup(of: Void.self) { g in
            var next = 0
            for _ in 0..<width where next < raws.count {
                let i = next, r = raws[i]; next += 1
                g.addTask { try? Renderer.renderRAW(r, quality: 90, to: tmp.appendingPathComponent("p\(i).heic")) }
            }
            while await g.next() != nil {
                guard next < raws.count else { continue }
                let i = next, r = raws[i]; next += 1
                g.addTask { try? Renderer.renderRAW(r, quality: 90, to: tmp.appendingPathComponent("p\(i).heic")) }
            }
        }
        let parallel = Date().timeIntervalSince(t2)
        lines.append(String(format: "one at a time: %.1f s (%.2f s per photo)", serial, serial / Double(max(raws.count, 1))))
        lines.append(String(format: "%d at a time: %.1f s (%.2f s per photo)", width, parallel, parallel / Double(max(raws.count, 1))))
        try? lines.joined(separator: "\n").write(to: outputDir.appendingPathComponent("render-timing.txt"), atomically: true, encoding: .utf8)
        try? FileManager.default.removeItem(at: tmp)
    }
    static var scanTiming: Bool { CommandLine.arguments.contains("--scan-timing") }

    /// `--scan-timing` (read-only): how long the gallery's scan takes with no cache, then with the cache, against
    /// the old one-at-a-time scan on the newest 3,000 photos. Results: reports/scan-timing.txt.
    @MainActor static func timeScan(outputDir: URL) async {
        var lines: [String] = []
        let serial = await Task.detached { () -> (Int, Double) in
            let o = PHFetchOptions()
            o.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
            o.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            o.fetchLimit = 3000
            let r = PHAsset.fetchAssets(with: o)
            let t = Date(); var n = 0
            r.enumerateObjects { a, _, _ in if LibraryIndex.makeItem(a, shared: nil) != nil { n += 1 } }
            return (r.count, Date().timeIntervalSince(t))
        }.value
        lines.append(String(format: "one at a time, newest %d photos: %.1f s", serial.0, serial.1))
        let cold = await Task.detached { () -> (LibraryIndex.ScanCache, Double) in
            let t = Date(); let c = LibraryIndex.runScan(cache: .init()) { _, _ in }; return (c, Date().timeIntervalSince(t))
        }.value
        lines.append(String(format: "new scan, no cache: %.1f s, %d photos with a RAW, %d without", cold.1, cold.0.items.count, cold.0.withoutRAW.count))
        let warm = await Task.detached { () -> (Int, Double) in
            let t = Date(); let c = LibraryIndex.runScan(cache: cold.0) { _, _ in }; return (c.items.count, Date().timeIntervalSince(t))
        }.value
        lines.append(String(format: "new scan, with cache: %.1f s, %d photos with a RAW", warm.1, warm.0))
        try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        try? lines.joined(separator: "\n").write(to: outputDir.appendingPathComponent("scan-timing.txt"), atomically: true, encoding: .utf8)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard Self.requested else { return }
        Task { @MainActor in
            if AppSelfTest.requested { _ = await AppSelfTest.run(outputDir: LaunchArgs.outputDir) }
            if Screenshots.requested { _ = await Screenshots.run(outputDir: LaunchArgs.outputDir) }
            if Self.renderTiming { await Self.timeRender(outputDir: LaunchArgs.outputDir) }
            if Self.scanTiming { await Self.timeScan(outputDir: LaunchArgs.outputDir) }
            // Read-only PoC check; the PoC window may never open on launch, so it runs here.
            if LaunchArgs.labVerify { _ = LabModel(outputDir: LaunchArgs.outputDir).verify() }
            try? "done".write(to: LaunchArgs.outputDir.appendingPathComponent("p2-done.txt"), atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
        }
    }
}
