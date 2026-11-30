import SwiftUI

/// Asks the owner to make the keep album and to add the photos whose RAW must stay. Shown once when there is no keep
/// album, and at Convert while it's missing or empty.
struct KeepAlbumSheet: View {
    @ObservedObject var app: AppModel
    @State private var failed: String?

    var body: some View {
        let kept = app.keptIDs
        VStack(alignment: .leading, spacing: 16) {
            Text(title(kept)).font(.system(size: 22, weight: .bold))
            Text(message(kept)).font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
            if kept != nil {
                VStack(alignment: .leading, spacing: 6) {
                    Text("1. Open Photos and select the photos to keep.")
                    Text("2. Drag them onto “\(KeepAlbum.title)” in the sidebar.")
                    Text("3. Come back here.")
                }
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
            }
            if let failed { Text(failed).font(.system(size: 12)).foregroundStyle(.orange) }
            HStack(spacing: 10) {
                if app.keepPrompt == .beforeConvert, (kept ?? []).isEmpty {
                    Button("Convert without keeping any") { app.convertWithoutKeeping() }.secondaryAction()
                } else if kept == nil {
                    Button("Not now") { app.closeKeepPrompt() }.secondaryAction()
                }
                Spacer()
                if kept == nil {
                    Button("Create album “\(KeepAlbum.title)”") {
                        Task { do { try await app.createKeepAlbum(); failed = nil } catch { failed = error.localizedDescription } }
                    }
                    .prominentAction()
                } else {
                    Button("Open Photos") { AppModel.openPhotos() }.secondaryAction()
                    Button("Done") { app.closeKeepPrompt() }.prominentAction()
                }
            }
        }
        .padding(28)
        .frame(width: 520)
    }

    private func title(_ kept: Set<String>?) -> String {
        guard let kept else { return "Keep some RAWs?" }
        return kept.isEmpty ? "Add the photos to keep" : "\(kept.count) \(kept.count == 1 ? "photo" : "photos") in “\(KeepAlbum.title)”"
    }

    private func message(_ kept: Set<String>?) -> String {
        kept == nil
            ? "Make an album called “\(KeepAlbum.title)” in Photos. Put every photo in it that should stay in its original format. RAW Merger leaves those photos alone."
            : "Photos in “\(KeepAlbum.title)” stay in their original format. RAW Merger shows them greyed out, and never converts or deletes them."
    }
}
