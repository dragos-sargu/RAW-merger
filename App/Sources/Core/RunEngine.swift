import Foundation

/// Runs one conversion from Convert to Done (0011 item 3): per photo, RAW backup → HEIC → copy in Photos → check →
/// backup deleted; then the check again after 5 minutes; then macOS's delete dialog for the checked originals; then
/// waiting for Recently Deleted to be emptied. Every step goes through the journal first, so Resume picks up where a
/// crash or quit left off without converting anything twice (0008, S4).
///
/// Safety (0004): only originals in this run's journal are ever deleted, only after their copy passed both checks,
/// and only through `PhotoStore.delete`, which shows macOS's confirmation.
@MainActor
final class RunEngine: ObservableObject {
    @Published private(set) var journal: RunJournal?
    @Published private(set) var isDriving = false
    /// Seconds left of the conversion, estimated from the photos done so far.
    @Published private(set) var secondsLeft: TimeInterval?
    /// Seconds until the second check (S5 #2).
    @Published private(set) var checkCountdown: TimeInterval?
    /// One line under the delete step when macOS's dialog was cancelled or failed.
    @Published private(set) var deleteMessage: String?
    /// One line under the Recently Deleted step after "I've deleted them".
    @Published private(set) var emptyMessage: String?
    /// The run just finished; the Done screen shows it until the owner presses Done.
    @Published private(set) var finished: RunJournal?

    let store: PhotoStore
    let journals: JournalStore
    let workRoot: URL
    let nextDay: NextDayStore
    /// 300 in the app; 0 in the self-test.
    var checkDelay: TimeInterval = 300
    var emptyPollInterval: TimeInterval = 10

    /// Test lab: what the run just did and what comes next, when it stopped in step mode.
    @Published private(set) var stoppedAt: String?
    /// Test lab: quit the app right after the next copy is added to Photos, before the journal records it, as a
    /// power cut would. Resume must then find that copy instead of making a second one.
    var quitAfterNextCopy = false

    private var pauseRequested = false
    private var durations: [TimeInterval] = []
    private var activity: NSObjectProtocol?

    init(store: PhotoStore, journals: JournalStore, workRoot: URL, nextDay: NextDayStore) {
        self.store = store
        self.journals = journals
        self.workRoot = workRoot
        self.nextDay = nextDay
        journal = journals.load()
        if journal?.phase == .done { finish() }
    }

    /// A run that hasn't reached Done and isn't being driven right now: the gallery shows the banner (S4 #8).
    var needsBanner: Bool { journal != nil && !isDriving && finished == nil }
    var isPausing: Bool { pauseRequested }

    // MARK: - Starting, pausing, resuming

    func start(_ items: [LibraryItem], quality: Int, stepMode: Bool = false) {
        guard journal == nil, !items.isEmpty, items.count <= SpaceEstimate.maxPerRun else { return }
        journal = RunJournal(items: items, quality: quality)
        if stepMode { journal?.stepMode = true }
        save()
        drive()
    }

    func resume() {
        guard journal != nil else { return }
        journal?.paused = false
        journal?.deleteDeclined = false
        deleteMessage = nil
        stoppedAt = nil
        save()
        drive()
    }

    /// Stops after the photo being converted now.
    func pause() { if journal != nil { pauseRequested = true; objectWillChange.send() } }

    /// "Delete N originals" after macOS's dialog was cancelled.
    func retryDelete() { resume() }

    func drive() {
        guard !isDriving, journal != nil else { return }
        Task { await run() }
    }

    // MARK: - The run

    func run() async {
        guard !isDriving else { return }
        isDriving = true
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiated, .idleSystemSleepDisabled], reason: "Converting photos")   // S4 #5
        defer {
            if let a = activity { ProcessInfo.processInfo.endActivity(a) }
            activity = nil
            isDriving = false
            pauseRequested = false
            secondsLeft = nil
            checkCountdown = nil
        }
        while let j = journal {
            switch j.phase {
            case .converting:
                for idx in j.items.indices where ![.checked, .failed].contains(journal!.items[idx].step) {
                    if pauseRequested { journal?.paused = true; save(); return }
                    let t0 = Date()
                    await process(idx)
                    durations.append(Date().timeIntervalSince(t0))
                    let left = journal!.items.filter { ![.checked, .failed].contains($0.step) }.count
                    let recent = durations.suffix(10)
                    secondsLeft = recent.reduce(0, +) / Double(recent.count) * Double(left)
                    if left > 0, stopForStep(stepText(idx) + " Next: the next photo.") { return }
                }
                secondsLeft = nil
                journal?.phase = .checking
                save()
                if stopForStep("All photos converted. Next: the check again after the wait.") { return }
            case .checking:
                let due = (j.lastCopyAt ?? Date()).addingTimeInterval(checkDelay)
                while Date() < due {
                    checkCountdown = due.timeIntervalSinceNow
                    try? await Task.sleep(for: .seconds(min(1, max(0.01, due.timeIntervalSinceNow))))
                }
                checkCountdown = nil
                secondCheck()
                journal?.phase = .deleting
                save()
                if stopForStep("Checked again. Next: macOS asks to delete \(journal?.deletable.count ?? 0) originals.") { return }
            case .deleting:
                if j.deleteDeclined { return }       // waits for "Delete N originals"
                await requestDelete()
                if journal?.phase == .deleting { return }
            case .emptying:
                if allEmptied(confirmed: false) {
                    complete()
                } else {
                    try? await Task.sleep(for: .seconds(emptyPollInterval))
                    if journal?.phase == .emptying, pauseRequested { return }
                }
            case .done:
                return
            }
        }
    }

    /// In step mode, stops the run here and says what happened and what's next.
    private func stopForStep(_ what: String) -> Bool {
        guard journal?.stepMode == true else { return false }
        journal?.paused = true
        save()
        stoppedAt = what
        return true
    }

    private func workDir(_ j: RunJournal) -> URL { workRoot.appendingPathComponent(j.id.uuidString) }

    /// One photo, from wherever the journal says it got to.
    private func process(_ idx: Int) async {
        guard let j = journal else { return }
        let dir = workDir(j)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let item = j.items[idx]
        let rawURL = dir.appendingPathComponent("\(idx)-\(item.rawFilename)")
        let heicURL = dir.appendingPathComponent("\(idx)-\(item.copyFilename)")
        func set(_ change: (inout RunJournal.Item) -> Void) { change(&journal!.items[idx]); save() }
        func cleanUp() {
            let fm = FileManager.default
            for u in (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [] where u.lastPathComponent.hasPrefix("\(idx)-") {
                try? fm.removeItem(at: u)
            }
        }
        let fm = FileManager.default
        do {
            // An interrupted add to Photos: adopt the copy it made, or make it again. Never two copies.
            if journal!.items[idx].step == .creating {
                if let found = store.findCopy(of: item.originalID, filename: item.copyFilename) {
                    set { $0.copyID = found; $0.step = .created }
                } else {
                    set { $0.step = .backedUp }
                }
            }
            // 1. The RAW backup, just before converting (0011 item 5a).
            if [.pending, .backingUp].contains(journal!.items[idx].step) || (journal!.items[idx].step == .backedUp && !fm.fileExists(atPath: rawURL.path)) {
                set { $0.step = .backingUp }
                try await store.exportRAW(of: item.originalID, to: rawURL)
                let needs = store.needsScriptMetadata(item.originalID)
                set { $0.step = .backedUp; $0.needsScriptMetadata = needs }
            }
            if journal!.items[idx].step == .rendered && !fm.fileExists(atPath: heicURL.path) { set { $0.step = .backedUp } }
            // 2. The HEIC: Apple render, or Photos' rendered edit (0009, 0011 item 2a).
            if journal!.items[idx].step == .backedUp {
                if !fm.fileExists(atPath: rawURL.path) { try await store.exportRAW(of: item.originalID, to: rawURL) }
                let q = journal!.quality
                if item.hasEdits {
                    let edit = dir.appendingPathComponent("\(idx)-edit")
                    try await store.exportRenderedEdit(of: item.originalID, to: edit)
                    try await Task.detached { try Renderer.encodeRenderedEdit(edit, quality: q, to: heicURL) }.value
                } else {
                    try await Task.detached { try Renderer.renderRAW(rawURL, quality: q, to: heicURL) }.value
                }
                set { $0.step = .rendered }
            }
            // 3. The copy in Photos. The journal says "creating" first, so a crash here is found on resume.
            if journal!.items[idx].step == .rendered {
                set { $0.step = .creating }
                let id = try await store.createCopy(of: item.originalID, file: heicURL, filename: item.copyFilename)
                if quitAfterNextCopy { exit(0) }   // Test lab: a power cut before the journal records the copy
                let bytes = ((try? fm.attributesOfItem(atPath: heicURL.path)[.size]) as? NSNumber)?.int64Value
                journal!.lastCopyAt = Date()
                set { $0.copyID = id; $0.copyBytes = bytes; $0.step = .created }
            }
            // 4. Title, caption, keywords, then the first check; the backup goes once it passes.
            if journal!.items[idx].step == .created, let copyID = journal!.items[idx].copyID {
                if journal!.items[idx].needsScriptMetadata { store.copyScriptMetadata(from: item.originalID, to: copyID) }
                let problems = store.check(copyID: copyID, against: item.originalID)
                if problems.isEmpty {
                    set { $0.step = .checked }
                } else {
                    set { $0.step = .failed; $0.failure = problems.joined(separator: "; ") }
                }
                cleanUp()
            }
        } catch {
            set { $0.step = .failed; $0.failure = error.localizedDescription }
            cleanUp()
        }
    }

    /// The check again, 5 minutes after the last copy, so a RAW Photos re-links late is caught (S5 #2).
    private func secondCheck() {
        guard let j = journal else { return }
        for idx in j.items.indices where j.items[idx].step == .checked && !j.items[idx].secondCheckPassed {
            let it = j.items[idx]
            let problems = it.copyID.map { store.check(copyID: $0, against: it.originalID) } ?? ["The copy is missing"]
            if problems.isEmpty {
                journal!.items[idx].secondCheckPassed = true
            } else {
                journal!.items[idx].step = .failed
                journal!.items[idx].failure = problems.joined(separator: "; ")
            }
        }
        save()
    }

    /// Asks once, at once, for every checked original. macOS's dialog is the only confirmation (S6 #1).
    private func requestDelete() async {
        guard let j = journal else { return }
        let ids = j.deletable.map(\.originalID)
        guard !ids.isEmpty else {
            if j.anyOriginalDeleted { journal?.phase = .emptying; save() } else { complete() }
            return
        }
        do {
            try await store.delete(ids)
            let set = Set(ids)
            for i in journal!.items.indices where set.contains(journal!.items[i].originalID) { journal!.items[i].originalDeleted = true }
            journal?.deletedAt = Date()
            journal?.deleteDeclined = false
            journal?.phase = .emptying
            deleteMessage = nil
        } catch PhotoStoreError.declined {
            journal?.deleteDeclined = true
            deleteMessage = nil
        } catch {
            journal?.deleteDeclined = true
            deleteMessage = error.localizedDescription
        }
        save()
    }

    /// Whether every deleted original has left Recently Deleted. When this macOS can't see into Recently Deleted,
    /// only the owner's "I've deleted them" can say so.
    private func allEmptied(confirmed: Bool) -> Bool {
        guard let j = journal else { return false }
        let p = store.presence(of: j.deletedOriginals.map(\.originalID)).values
        return p.allSatisfy { $0 == .gone || (confirmed && $0 == .goneOrRecentlyDeleted) }
    }

    /// "I've deleted them" (S6 #3): checks the originals are gone, or says how many are still there.
    func confirmEmptied() {
        guard let j = journal, j.phase == .emptying else { return }
        let p = store.presence(of: j.deletedOriginals.map(\.originalID)).values
        let waiting = p.filter { $0 == .recentlyDeleted }.count
        let back = p.filter { $0 == .inLibrary }.count
        if allEmptied(confirmed: true) {
            emptyMessage = nil
            complete()
        } else if back > 0 {
            emptyMessage = "\(back) \(back == 1 ? "original is" : "originals are") back in your library. Delete \(back == 1 ? "it" : "them") again in Photos, or keep \(back == 1 ? "it" : "them")."
        } else {
            emptyMessage = "\(waiting) \(waiting == 1 ? "is" : "are") still in Recently Deleted."
        }
    }

    private func complete() {
        journal?.phase = .done
        journal?.doneAt = Date()
        save()
        finished = journal
    }

    /// Done on the last screen: the run is over. Its pairs are kept for the next-day check (S7), then the journal
    /// and its work folder go.
    func finish() {
        if let j = journal {
            let pairs = j.items.filter(\.originalDeleted).compactMap { i in i.copyID.map { NextDayCheck.Pair(originalID: i.originalID, copyID: $0) } }
            if !pairs.isEmpty { nextDay.add(NextDayCheck(runID: j.id, due: (j.doneAt ?? Date()).addingTimeInterval(24 * 3600), pairs: pairs)) }
            try? FileManager.default.removeItem(at: workDir(j))
        }
        journals.remove()
        journal = nil
        finished = nil
        emptyMessage = nil
        deleteMessage = nil
    }

    private func stepText(_ idx: Int) -> String {
        guard let it = journal?.items[idx] else { return "" }
        let n = (journal?.processed ?? 0)
        return it.step == .checked ? "Photo \(n) of \(journal?.total ?? 0) (\(it.rawFilename)) converted and checked; its RAW backup is deleted."
            : "Photo \(n) of \(journal?.total ?? 0) (\(it.rawFilename)) skipped: \(it.failure ?? "")."
    }

    // MARK: - Undo (0008's roll back, 0011 item 5c)

    enum UndoOutcome: Equatable { case undone(copies: Int), needsRecovery(originals: Int), declined, failed(String) }

    /// Deletes the copies this run made (macOS confirms; they go to Recently Deleted) and leaves the originals as
    /// they were. If originals were already deleted, they must be recovered in Photos first.
    func undo() async -> UndoOutcome {
        guard let j = journal, !isDriving else { return .failed("The run is still going") }
        if j.anyOriginalDeleted {
            let p = store.presence(of: j.deletedOriginals.map(\.originalID))
            let missing = p.values.filter { $0 != .inLibrary }.count
            if missing > 0 { return .needsRecovery(originals: missing) }
        }
        var copies = j.items.compactMap(\.copyID)
        for it in j.items where it.step == .creating && it.copyID == nil {
            if let found = store.findCopy(of: it.originalID, filename: it.copyFilename) { copies.append(found) }
        }
        if copies.isEmpty { discard(); return .undone(copies: 0) }
        do {
            try await store.delete(copies)
            discard()
            return .undone(copies: copies.count)
        } catch PhotoStoreError.declined {
            return .declined
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    private func discard() {
        if let j = journal { try? FileManager.default.removeItem(at: workDir(j)) }
        journals.remove()
        journal = nil
    }

    // MARK: -

    private func save() {
        guard let j = journal else { return }
        do { try journals.save(j) } catch { NSLog("RAW Merger: journal not saved: \(error)") }
    }

    /// For the screenshot mode: shows a run in a given state without driving it.
    func show(_ j: RunJournal?, finished f: RunJournal? = nil, countdown: TimeInterval? = nil, secondsLeft s: TimeInterval? = nil) {
        journal = j; finished = f; checkCountdown = countdown; secondsLeft = s
    }
}
