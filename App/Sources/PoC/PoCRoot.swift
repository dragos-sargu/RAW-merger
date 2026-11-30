import SwiftUI
import AppKit

/// Launch arguments:
///   --out <dir>   where reports are written (default: ~/Library/Application Support/RAW-merger/reports)
///   --scan        start the read-only inventory as soon as the app opens
enum LaunchArgs {
    static var outputDir: URL {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--out"), i + 1 < args.count {
            return URL(fileURLWithPath: (args[i + 1] as NSString).expandingTildeInPath)
        }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("RAW-merger/reports")
    }
    static var autoScan: Bool { CommandLine.arguments.contains("--scan") }
    static var labStatus: Bool { CommandLine.arguments.contains("--lab-status") }
    static var labCopy: Bool { CommandLine.arguments.contains("--lab-copy") }
    static var labProbe: Bool { CommandLine.arguments.contains("--lab-probe") }
    static var labDeleteCopies: Int? {
        let a = CommandLine.arguments
        guard let i = a.firstIndex(of: "--lab-delete-copies") else { return nil }
        return i + 1 < a.count ? Int(a[i + 1]) ?? 0 : 0   // 0 = all
    }
    static var labVerify: Bool { CommandLine.arguments.contains("--lab-verify") }
    static var labClearAlbum: Bool { CommandLine.arguments.contains("--lab-clear-album") }
    static var p2MetaScan: Bool { CommandLine.arguments.contains("--p2-meta-scan") }
    static var p2ConvertProbe: Bool { CommandLine.arguments.contains("--p2-convert-probe") }
    static var p2Compare: Bool { CommandLine.arguments.contains("--p2-compare") }
    static var renderSelfTest: Bool { CommandLine.arguments.contains("--render-selftest") }
    static var conversionDryRun: Bool { CommandLine.arguments.contains("--conversion-dryrun") }
    static var renderSamples: Bool { CommandLine.arguments.contains("--render-samples") }
    static var p2LibraryScope: Bool { CommandLine.arguments.contains("--p2-library-scope") }

    /// The PoC tabs and probes are development tools. They open instead of the gallery with `--poc`,
    /// or when any PoC launch argument is given, so the headless checks in CLAUDE.md keep working.
    static var pocMode: Bool {
        let a = CommandLine.arguments
        return a.contains("--poc") || autoScan || labStatus || labCopy || labProbe || labDeleteCopies != nil || labVerify
            || labClearAlbum || p2MetaScan || p2ConvertProbe || p2Compare || renderSelfTest || conversionDryRun
            || renderSamples || p2LibraryScope
    }
}

/// The proof-of-concept window: Inventory, Test lab and Render test tabs, plus the headless probes.
struct PoCRoot: View {
    @StateObject private var inventory = InventoryModel(outputDir: LaunchArgs.outputDir)
    @StateObject private var lab = LabModel(outputDir: LaunchArgs.outputDir)
    @StateObject private var renderLab = RenderLabModel(outputDir: LaunchArgs.outputDir)

    var body: some View {
            TabView {
                InventoryView(model: inventory, lab: lab).tabItem { Text("Inventory") }
                LabView(model: lab).tabItem { Text("Test lab") }
                RenderLabView(model: renderLab).tabItem { Text("Render test") }
            }
                .frame(minWidth: 820, minHeight: 560)
                .task {
                    if LaunchArgs.autoScan { await inventory.scan() }
                    if LaunchArgs.p2MetaScan { Phase2.metaScan(outputDir: LaunchArgs.outputDir) }
                    if LaunchArgs.p2ConvertProbe { await Phase2.convertProbe(outputDir: LaunchArgs.outputDir) }
                    if LaunchArgs.p2Compare { Phase2.compare(outputDir: LaunchArgs.outputDir) }
                    if LaunchArgs.renderSamples {
                        renderLab.useProbeSamples(outputDir: LaunchArgs.outputDir); await renderLab.renderAll()
                        try? "done".write(to: LaunchArgs.outputDir.appendingPathComponent("p2-done.txt"), atomically: true, encoding: .utf8)
                    }
                    if LaunchArgs.conversionDryRun {
                        // Read-only: renders the probe samples with the default conversion into reports/conversion-dryrun.
                        let out = LaunchArgs.outputDir.appendingPathComponent("conversion-dryrun")
                        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
                        var log: [String] = []
                        for d in (try? FileManager.default.contentsOfDirectory(at: LaunchArgs.outputDir.appendingPathComponent("render-lab"), includingPropertiesForKeys: nil)) ?? [] {
                            guard let raw = (try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil))?.first(where: { $0.lastPathComponent.hasPrefix("original.") }) else { continue }
                            let dst = out.appendingPathComponent(d.lastPathComponent + ".HEIC")
                            do { try Conversion.renderRAWFile(raw, quality: 0.9, to: dst); log.append("ok \(dst.lastPathComponent)") }
                            catch { log.append("FAIL \(d.lastPathComponent): \(error.localizedDescription)") }
                        }
                        try? log.joined(separator: "\n").write(to: out.appendingPathComponent("log.txt"), atomically: true, encoding: .utf8)
                        try? "done".write(to: LaunchArgs.outputDir.appendingPathComponent("p2-done.txt"), atomically: true, encoding: .utf8)
                    }
                    if LaunchArgs.renderSelfTest {
                        _ = await RenderCompareSelfTest.run(model: renderLab)
                        try? "done".write(to: LaunchArgs.outputDir.appendingPathComponent("p2-done.txt"), atomically: true, encoding: .utf8)
                    }
                    if LaunchArgs.p2LibraryScope { LibraryScope.probe(outputDir: LaunchArgs.outputDir) }
                    if LaunchArgs.p2MetaScan || LaunchArgs.p2ConvertProbe || LaunchArgs.p2Compare || LaunchArgs.p2LibraryScope {
                        try? "done".write(to: LaunchArgs.outputDir.appendingPathComponent("p2-done.txt"), atomically: true, encoding: .utf8)
                    }
                    if let n = LaunchArgs.labDeleteCopies {
                        let msg = await lab.deleteRepairedCopies(limit: n == 0 ? nil : n)
                        try? msg.write(to: LaunchArgs.outputDir.appendingPathComponent("delete-result.txt"), atomically: true, encoding: .utf8)
                    }
                    if LaunchArgs.labVerify { _ = lab.verify() }
                    if LaunchArgs.labProbe { await lab.runProbe() }
                    if LaunchArgs.labClearAlbum { await lab.clearAlbum() }
                    if LaunchArgs.labCopy { lab.refresh(); await lab.createJPEGCopies() }
                    if LaunchArgs.labStatus || LaunchArgs.labCopy || LaunchArgs.labProbe || LaunchArgs.labClearAlbum { lab.refresh(); lab.writeStatus() }
                }
    }
}

struct InventoryView: View {
    @ObservedObject var model: InventoryModel
    @ObservedObject var lab: LabModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading) {
                    Text("RAW+JPEG inventory").font(.title2.bold())
                    Text("Scanning is read-only. Pick a test batch below; adding to the test album only changes album membership.").foregroundStyle(.secondary)
                }
                Spacer()
                if let url = model.lastReportURL {
                    Button("Show report") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                }
                Button(model.isScanning ? "Scanning…" : "Scan library") { Task { await model.scan() } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.isScanning)
            }
            if model.isScanning { ProgressView(value: model.progress) }
            if let err = model.error { Text(err).foregroundStyle(.red) }
            if let s = model.summary { SummaryGrid(s: s) }
            if !model.pairs.isEmpty { PairBrowser(model: model, lab: lab) }
            Spacer(minLength: 0)
        }
        .padding(20)
    }
}

struct SummaryGrid: View {
    let s: InventorySummary
    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 6) {
            GridRow { Text("Photos scanned"); Text("\(s.imageAssets) of \(s.totalAssets) assets") }
            GridRow { Text("RAW+JPEG pairs"); Text("\(s.pairCount)") }
            GridRow { Text("Space used by RAW halves").bold(); Text(s.pairRawBytes.formattedBytes).bold() }
            GridRow { Text("Space used by JPEG halves"); Text(s.pairJpegBytes.formattedBytes) }
            GridRow { Text("Pairs with edits"); Text("\(s.pairsWithEdits)") }
            GridRow { Text("Pairs using RAW as original"); Text("\(s.pairsRawIsOriginal)") }
            GridRow { Text("RAW-only photos (not pairs)"); Text("\(s.rawOnlyCount), \(s.rawOnlyBytes.formattedBytes)") }
        }
    }
}

struct LabView: View {
    @ObservedObject var model: LabModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Keep-JPEG test").font(.title2.bold())
            Text("Only touches photos in the album “\(LabModel.albumName)”. Step 1 adds JPEG-only copies. Step 2 moves the originals to Recently Deleted, after a macOS confirmation.")
                .foregroundStyle(.secondary)
            HStack {
                Button("Refresh") { model.refresh() }
                Button("1. Create JPEG-only copies") { Task { await model.createJPEGCopies() } }
                    .disabled(model.busy || model.testPairs.isEmpty)
                Button("Verify each photo") { _ = model.verify() }
                Button("2. Delete originals") { Task { await model.deleteOriginals() } }
                    .disabled(model.busy || !model.log.contains { $0.newID != nil && $0.originalDeletedAt == nil })
            }
            GroupBox("Clean up the first round (copies that got their RAW back)") {
                HStack {
                    Button("Delete 1 copy and check its original") {
                        Task { model.status = await model.deleteRepairedCopies(limit: 1); model.refresh() }
                    }
                    Button("Delete the remaining copies") {
                        Task { model.status = await model.deleteRepairedCopies(limit: nil); model.refresh() }
                    }
                    Spacer()
                }
            }
            Text(model.status).textSelection(.enabled)
            if !model.verifyRows.isEmpty {
                Table(model.verifyRows) {
                    TableColumn("") { Text($0.ok ? "✓" : "✗").foregroundStyle($0.ok ? .green : .red) }.width(20)
                    TableColumn("RAW file", value: \.rawFilename)
                    TableColumn("JPEG copy") { r in Text(r.copyFound ? (r.copyJPEGOnly ? "JPEG only" : "RAW came back") : "missing") }
                    TableColumn("Same date") { r in Text(r.dateMatches.map { $0 ? "yes" : "NO" } ?? "?") }
                    TableColumn("Original is") { Text($0.originalState) }
                }
            } else {
            List(model.log) { e in
                VStack(alignment: .leading) {
                    Text(e.rawFilename).bold()
                    Text("RAW \(e.rawBytes.formattedBytes), JPEG \(e.jpegBytes.formattedBytes), copy: \(e.newID == nil ? "no" : "yes"), original deleted: \(e.originalDeletedAt == nil ? "no" : "yes")")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            }
        }
        .padding(20)
        .onAppear { model.refresh() }
    }
}
