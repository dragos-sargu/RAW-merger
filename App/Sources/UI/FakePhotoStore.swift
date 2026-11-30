import Foundation

/// An in-memory Photos library for the self-test and the screenshots. Never touches the real library.
final class FakePhotoStore: PhotoStore {
    struct Photo { var date: Date?; var hasRAW: Bool; var favorite = false; var presence: PrivatePhotos.Presence = .inLibrary; var copyOf: String?; var filename = "" }

    var photos: [String: Photo] = [:]
    /// A RAW file on disk that every export hands out.
    var sampleRAW: URL?
    var sampleEdit: URL?
    var failExport: Set<String> = []
    /// Copies of these originals get their RAW re-linked (the check must catch it).
    var relinkRAW: Set<String> = []
    var declineNextDelete = false
    /// The keep album's photos; nil when there is no keep album.
    var kept: Set<String>?
    func keptIDs() -> Set<String>? { kept }
    func createKeepAlbum() async throws { kept = kept ?? [] }
    var scriptMetadata: Set<String> = []
    private(set) var deleteCalls: [[String]] = []
    private(set) var createCalls = 0
    private(set) var scriptCopies: [String] = []
    private var nextID = 1

    func addOriginal(_ id: String, date: Date = Date(timeIntervalSince1970: 1_700_000_000)) {
        photos[id] = Photo(date: date, hasRAW: true)
    }

    func needsScriptMetadata(_ originalID: String) -> Bool { scriptMetadata.contains(originalID) }

    func exportRAW(of originalID: String, to url: URL) async throws {
        if failExport.contains(originalID) { throw PhotoStoreError.missing }
        guard let s = sampleRAW else { throw PhotoStoreError.missing }
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.copyItem(at: s, to: url)
    }

    func exportRenderedEdit(of originalID: String, to url: URL) async throws {
        guard let s = sampleEdit else { throw PhotoStoreError.notRendered }
        try? FileManager.default.removeItem(at: url)
        try FileManager.default.copyItem(at: s, to: url)
    }

    func createCopy(of originalID: String, file: URL, filename: String) async throws -> String {
        guard Renderer.hasTag(file) else { throw PhotoStoreError.noPlaceholder }
        createCalls += 1
        let id = "copy-\(nextID)"; nextID += 1
        var copy = Photo(date: photos[originalID]?.date, hasRAW: relinkRAW.contains(originalID), copyOf: originalID, filename: filename)
        copy.favorite = photos[originalID]?.favorite ?? false   // as PhotoKitStore sets req.isFavorite
        photos[id] = copy
        return id
    }

    private(set) var batchSizes: [Int] = []
    func createCopies(_ requests: [CopyRequest]) async throws -> [String] {
        batchSizes.append(requests.count)
        var ids: [String] = []
        for r in requests { ids.append(try await createCopy(of: r.originalID, file: r.file, filename: r.filename)) }
        return ids
    }

    func findCopy(of originalID: String, filename: String) -> String? {
        photos.first { $0.value.copyOf == originalID && $0.value.filename == filename && $0.value.presence == .inLibrary }?.key
    }

    func copyScriptMetadata(from originalID: String, to copyID: String) { scriptCopies.append(copyID) }

    func check(copyID: String, against originalID: String) -> [String] {
        guard let c = photos[copyID], c.presence == .inLibrary else { return ["The copy is missing"] }
        var problems: [String] = []
        if c.hasRAW { problems.append("The RAW came back on the copy") }
        if c.favorite != (photos[originalID]?.favorite ?? false) { problems.append("Different favourite") }
        return problems
    }

    func delete(_ ids: [String]) async throws {
        deleteCalls.append(ids)
        if declineNextDelete { declineNextDelete = false; throw PhotoStoreError.declined }
        for id in ids { photos[id]?.presence = .recentlyDeleted }
    }

    func presence(of ids: [String]) -> [String: PrivatePhotos.Presence] {
        Dictionary(ids.map { ($0, photos[$0]?.presence ?? .gone) }, uniquingKeysWith: { a, _ in a })
    }

    func hasRAW(_ id: String) -> Bool { photos[id]?.hasRAW ?? false }

    /// The owner empties Recently Deleted in Photos.
    func emptyRecentlyDeleted() { for (k, v) in photos where v.presence == .recentlyDeleted { photos[k]?.presence = .gone } }
}
