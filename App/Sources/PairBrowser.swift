import SwiftUI
import Photos

/// Lists every RAW+JPEG pair from the last scan so the user can pick a test batch.
struct PairBrowser: View {
    @ObservedObject var model: InventoryModel
    @ObservedObject var lab: LabModel
    @State private var year = "All"
    @State private var selection = Set<String>()
    @State private var sortOrder = [KeyPathComparator(\PairRecord.sortDate)]

    private var years: [String] {
        ["All"] + Set(model.pairs.map(\.year)).sorted(by: >)
    }

    private var rows: [PairRecord] {
        let filtered = year == "All" ? model.pairs : model.pairs.filter { $0.year == year }
        return filtered.sorted(using: sortOrder)
    }

    private var selectedBytes: Int64 {
        model.pairs.filter { selection.contains($0.id) }.reduce(0) { $0 + $1.rawBytes }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("RAW+JPEG pairs").font(.headline)
                Picker("Year", selection: $year) { ForEach(years, id: \.self) { Text($0) } }
                    .frame(width: 160)
                Spacer()
                Text("\(selection.count) selected, RAW \(selectedBytes.formattedBytes)").foregroundStyle(.secondary)
                Button("Clear selection") { selection.removeAll() }.disabled(selection.isEmpty)
                Button("Add to “\(LabModel.albumName)”") {
                    Task { await lab.addToAlbum(Array(selection)); selection.removeAll() }
                }
                .disabled(selection.isEmpty || lab.busy)
            }
            Table(rows, selection: $selection, sortOrder: $sortOrder) {
                TableColumn("") { Thumbnail(id: $0.id) }.width(64)
                TableColumn("Date", value: \.sortDate) {
                    Text($0.creationDate?.formatted(date: .abbreviated, time: .shortened) ?? "–")
                }
                TableColumn("RAW", value: \.rawFilename)
                TableColumn("RAW size", value: \.rawBytes) { Text($0.rawBytes.formattedBytes) }
                TableColumn("JPEG size", value: \.jpegBytes) { Text($0.jpegBytes.formattedBytes) }
                TableColumn("Edited") { Text($0.hasEdits ? "yes (skipped)" : "") }
                TableColumn("Fav") { Text($0.isFavorite ? "★" : "") }.width(30)
            }
            Text("Shift- or Cmd-click to select several. Edited photos are skipped by the test.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

extension PairRecord {
    var sortDate: Date { creationDate ?? .distantPast }
    var year: String {
        creationDate.map { String(Calendar(identifier: .gregorian).component(.year, from: $0)) } ?? "unknown"
    }
}

struct Thumbnail: View {
    let id: String
    @State private var image: NSImage?

    var body: some View {
        Group {
            if let image { Image(nsImage: image).resizable().scaledToFill() }
            else { Color.gray.opacity(0.15) }
        }
        .frame(width: 56, height: 42)
        .clipped()
        .task(id: id) {
            guard image == nil,
                  let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else { return }
            let opts = PHImageRequestOptions()
            opts.deliveryMode = .opportunistic
            opts.isNetworkAccessAllowed = true
            PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 112, height: 84),
                                                  contentMode: .aspectFill, options: opts) { img, _ in
                if let img { DispatchQueue.main.async { image = img } }
            }
        }
    }
}
