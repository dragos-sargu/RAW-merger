import Cocoa
import UniformTypeIdentifiers

/// Photos ▸ Share ▸ RAW Merger (0013). Reads what Photos hands over (exported files), sends each file's name,
/// capture time and size to the app, and closes. The app finds the originals and selects them in the gallery;
/// nothing is converted until you press Convert there. This extension never touches the library.
final class ShareViewController: NSViewController {
    override var nibName: NSNib.Name? { nil }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 320, height: 80))
        let label = NSTextField(labelWithString: "Sending to RAW Merger…")
        label.frame = NSRect(x: 20, y: 30, width: 280, height: 20)
        view.addSubview(label)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        Task { await send() }
    }

    private func send() async {
        let items = (extensionContext?.inputItems as? [NSExtensionItem]) ?? []
        var photos: [SharedPhoto] = []
        for item in items {
            for provider in item.attachments ?? [] {
                if let p = await Self.describe(provider) { photos.append(p) }
            }
        }
        if let url = SharePayload.url(photos) { NSWorkspace.shared.open(url) }
        extensionContext?.completeRequest(returningItems: nil, completionHandler: nil)
    }

    /// The file Photos offers for one photo: a file URL when it gives one, else a copy of the image data.
    private static func describe(_ provider: NSItemProvider) async -> SharedPhoto? {
        let types = provider.registeredTypeIdentifiers
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            let url: URL? = await withCheckedContinuation { cont in
                _ = provider.loadObject(ofClass: URL.self) { url, _ in cont.resume(returning: url) }
            }
            if let url {
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                return SharePayload.describe(file: url, types: types)
            }
        }
        guard let type = types.first(where: { UTType($0)?.conforms(to: .image) ?? false }) ?? types.first else { return nil }
        return await withCheckedContinuation { cont in
            // The file only exists until this handler returns, so it is read here.
            _ = provider.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
                guard let url else { cont.resume(returning: nil); return }
                var name = url.lastPathComponent
                if let n = provider.suggestedName {
                    name = (n as NSString).pathExtension.isEmpty ? n + "." + url.pathExtension : n
                }
                cont.resume(returning: SharePayload.describe(file: url, name: name, types: types))
            }
        }
    }
}
