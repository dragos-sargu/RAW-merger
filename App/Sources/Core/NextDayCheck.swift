import Foundation
@preconcurrency import UserNotifications

/// A finished run's copies and originals, checked again about a day later (S7).
struct NextDayCheck: Codable, Equatable, Identifiable {
    struct Pair: Codable, Equatable { let originalID: String; let copyID: String }
    var id: UUID { runID }
    let runID: UUID
    let due: Date
    let pairs: [Pair]
}

/// What the next-day check found. Empty means all is well, and nothing is shown (S7 #2).
struct NextDayProblem: Equatable {
    let check: NextDayCheck
    var copiesMissing = 0
    var copiesWithRAW = 0
    /// Originals that are back in the library, whose copies are fine: they can be deleted again.
    var originalsBack: [String] = []

    var isEmpty: Bool { copiesMissing == 0 && copiesWithRAW == 0 && originalsBack.isEmpty }

    var summary: String {
        var parts: [String] = []
        if !originalsBack.isEmpty { parts.append("\(originalsBack.count) \(originalsBack.count == 1 ? "original is" : "originals are") back in your library") }
        if copiesWithRAW > 0 { parts.append("\(copiesWithRAW) \(copiesWithRAW == 1 ? "copy has" : "copies have") a RAW again") }
        if copiesMissing > 0 { parts.append("\(copiesMissing) \(copiesMissing == 1 ? "copy is" : "copies are") missing") }
        return parts.joined(separator: ", ")
    }
}

/// Keeps the pending next-day checks on disk and runs the ones that are due.
@MainActor
final class NextDayStore: ObservableObject {
    @Published private(set) var problem: NextDayProblem?
    private let url: URL
    private(set) var checks: [NextDayCheck] = []

    init(url: URL) {
        self.url = url
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        checks = (try? Data(contentsOf: url)).flatMap { try? dec.decode([NextDayCheck].self, from: $0) } ?? []
    }

    func add(_ c: NextDayCheck) { checks.append(c); save() }

    /// Runs every due check. Problems show in the gallery banner and as a notification.
    func runDue(store: PhotoStore, now: Date = Date(), notify: Bool = true) {
        guard problem == nil else { return }
        for c in checks where c.due <= now {
            var p = NextDayProblem(check: c)
            let copies = store.presence(of: c.pairs.map(\.copyID))
            let originals = store.presence(of: c.pairs.map(\.originalID))
            for pair in c.pairs {
                let present = copies[pair.copyID] == .inLibrary
                let withRAW = present && store.hasRAW(pair.copyID)
                if !present { p.copiesMissing += 1 } else if withRAW { p.copiesWithRAW += 1 }
                if originals[pair.originalID] == .inLibrary, present, !withRAW { p.originalsBack.append(pair.originalID) }
            }
            if p.isEmpty {
                remove(c)
            } else {
                problem = p
                if notify { Self.notify(p.summary) }
                return
            }
        }
    }

    /// "Delete them again": macOS confirms, as for any delete.
    func deleteOriginalsAgain(store: PhotoStore) async -> Bool {
        guard let p = problem else { return false }
        do {
            let kept = store.keptIDs() ?? []
            try await store.delete(p.originalsBack.filter { !kept.contains($0) })
            dismiss()
            return true
        } catch { return false }
    }

    func dismiss() {
        if let p = problem { remove(p.check) }
        problem = nil
    }

    private func remove(_ c: NextDayCheck) { checks.removeAll { $0.runID == c.runID }; save() }

    private func save() {
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? enc.encode(checks).write(to: url, options: .atomic)
    }

    private static func notify(_ text: String) {
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert]) { ok, _ in
            guard ok else { return }
            let c = UNMutableNotificationContent()
            c.title = "Yesterday's run needs a look"
            c.body = text
            center.add(UNNotificationRequest(identifier: "next-day-check", content: c, trigger: nil))
        }
    }

    /// For the self-test and screenshots.
    func show(_ p: NextDayProblem?) { problem = p }
}
