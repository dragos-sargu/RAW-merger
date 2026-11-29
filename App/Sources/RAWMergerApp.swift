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
}

@main
struct RAWMergerApp: App {
    @StateObject private var inventory = InventoryModel(outputDir: LaunchArgs.outputDir)
    @StateObject private var lab = LabModel(outputDir: LaunchArgs.outputDir)

    var body: some Scene {
        WindowGroup("RAW Merger") {
            TabView {
                InventoryView(model: inventory).tabItem { Text("Inventory") }
                LabView(model: lab).tabItem { Text("Test lab") }
            }
                .frame(minWidth: 820, minHeight: 560)
                .task {
                    if LaunchArgs.autoScan { await inventory.scan() }
                    if LaunchArgs.labCopy { lab.refresh(); await lab.createJPEGCopies() }
                    if LaunchArgs.labStatus || LaunchArgs.labCopy { lab.refresh(); lab.writeStatus() }
                }
        }
    }
}

struct InventoryView: View {
    @ObservedObject var model: InventoryModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                VStack(alignment: .leading) {
                    Text("RAW+JPEG inventory").font(.title2.bold())
                    Text("Read-only. Nothing in your library is changed.").foregroundStyle(.secondary)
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
            if !model.pairs.isEmpty {
                Text("Largest RAW halves").font(.headline)
                Table(model.pairs.prefix(200).map { $0 }) {
                    TableColumn("Date") { Text($0.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? "–") }
                    TableColumn("RAW") { Text($0.rawFilename) }
                    TableColumn("RAW size") { Text($0.rawBytes.formattedBytes) }
                    TableColumn("JPEG size") { Text($0.jpegBytes.formattedBytes) }
                    TableColumn("Edited") { Text($0.hasEdits ? "yes" : "") }
                    TableColumn("Fav") { Text($0.isFavorite ? "★" : "") }
                }
            }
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
                Button("2. Delete originals") { Task { await model.deleteOriginals() } }
                    .disabled(model.busy || !model.log.contains { $0.newID != nil && $0.originalDeletedAt == nil })
            }
            Text(model.status)
            List(model.log) { e in
                VStack(alignment: .leading) {
                    Text(e.rawFilename).bold()
                    Text("RAW \(e.rawBytes.formattedBytes), JPEG \(e.jpegBytes.formattedBytes), copy: \(e.newID == nil ? "no" : "yes"), original deleted: \(e.originalDeletedAt == nil ? "no" : "yes")")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .padding(20)
        .onAppear { model.refresh() }
    }
}
