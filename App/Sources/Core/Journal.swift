import Foundation

/// The journal (glossary): the app's record on disk of one run, each photo in it and how far it got. Written before
/// and after every step of every photo and flushed to disk, so it is true after a power cut (0008 item 2, S4 #7).
struct RunJournal: Codable, Equatable {
    enum Phase: String, Codable {
        case converting       // backup → copy → first check, photo by photo
        case checking         // the check again after 5 minutes (S5 #2)
        case deleting         // macOS asks to delete the checked originals (S6 #1)
        case emptying         // waiting for Recently Deleted to be emptied in Photos (S6 #2–3)
        case done
    }

    enum Step: String, Codable {
        case pending
        case backingUp        // the RAW backup is being written
        case backedUp
        case rendered         // the HEIC is on disk, not yet in Photos
        case creating         // the copy is being added to Photos: on resume, look for it before making another
        case created          // the copy is in Photos
        case checked          // the copy passed its check; the backup is deleted
        case failed           // skipped; its original is left alone (S4 #6)
    }

    struct Item: Codable, Equatable, Identifiable {
        var id: String { originalID }
        let originalID: String
        let rawFilename: String
        let kind: LibraryItem.Kind
        let hasEdits: Bool
        let rawBytes: Int64
        let lossyBytes: Int64
        let creationDate: Date?
        var needsScriptMetadata = false
        var step: Step = .pending
        var copyID: String?
        var copyBytes: Int64?
        var failure: String?
        var secondCheckPassed = false
        var originalDeleted = false

        /// The file name the copy gets in Photos: the RAW's name with .HEIC.
        var copyFilename: String { (rawFilename as NSString).deletingPathExtension + ".HEIC" }
        var originalBytes: Int64 { rawBytes + lossyBytes }
    }

    var id = UUID()
    var startedAt = Date()
    /// The quality this run converts with (0009: a run records it; changing the setting doesn't touch it).
    var quality: Int
    var phase: Phase = .converting
    var paused = false
    var items: [Item]
    /// When the last copy was made; the second check runs 5 minutes after it.
    var lastCopyAt: Date?
    /// macOS's delete dialog was cancelled; the step waits with a button (S6 #1).
    var deleteDeclined = false
    var deletedAt: Date?
    var doneAt: Date?
    /// Test lab: stop after every photo and before every step, so the owner can look in Photos at each state.
    var stepMode: Bool?

    init(items: [LibraryItem], quality: Int) {
        self.quality = quality
        self.items = items.map {
            Item(originalID: $0.id, rawFilename: $0.rawFilename, kind: $0.kind, hasEdits: $0.hasEdits,
                 rawBytes: $0.rawBytes, lossyBytes: $0.lossyBytes, creationDate: $0.date)
        }
    }

    // MARK: Counts the screens show

    var total: Int { items.count }
    var processed: Int { items.filter { $0.step == .checked || $0.step == .failed }.count }
    var converted: Int { items.filter { $0.step == .checked }.count }
    var skipped: Int { items.filter { $0.step == .failed }.count }
    var copiesMade: Int { items.filter { $0.copyID != nil }.count }
    /// Originals whose copy passed both checks: the only ones ever offered for deletion (S5 #3).
    var deletable: [Item] { items.filter { $0.step == .checked && $0.secondCheckPassed && !$0.originalDeleted } }
    var deletedOriginals: [Item] { items.filter(\.originalDeleted) }
    var anyOriginalDeleted: Bool { items.contains(where: \.originalDeleted) }
    /// Space freed once the deleted originals leave Recently Deleted: their size minus their copies'.
    var freedBytes: Int64 { deletedOriginals.reduce(0) { $0 + $1.originalBytes - ($1.copyBytes ?? 0) } }
}

/// Reads and writes the journal of the current run. One run at a time (0011 item 4), so one file.
final class JournalStore {
    let url: URL
    init(url: URL) { self.url = url }

    func load() -> RunJournal? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(RunJournal.self, from: d)
    }

    /// Writes to a temporary file, flushes it to the disk, then swaps it in, so a power cut leaves either the old
    /// journal or the new one, never half of one.
    func save(_ j: RunJournal) throws {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(j)
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let tmp = dir.appendingPathComponent(".\(url.lastPathComponent).tmp")
        FileManager.default.createFile(atPath: tmp.path, contents: nil)
        let h = try FileHandle(forWritingTo: tmp)
        try h.write(contentsOf: data)
        try h.synchronize()
        try h.close()
        if rename(tmp.path, url.path) != 0 {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSLocalizedDescriptionKey: "Could not save the journal"])
        }
    }

    func remove() { try? FileManager.default.removeItem(at: url) }
}
