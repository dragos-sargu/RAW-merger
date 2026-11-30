import Foundation

/// Runs one conversion from Convert to Done (0011 item 3): per photo, RAW backup → HEIC → copy in Photos → check →
/// backup deleted; then every copy checked again (no wait, 0014); then macOS's delete dialog for the checked originals; then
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
    /// Seconds between the last copy and the second check. 0 since 0014 (provisional); kept so the wait can return.
    var checkDelay: TimeInterval = 0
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
        let kept = store.keptIDs() ?? []
        let items = items.filter { !kept.contains($0.id) }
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
                // A pipeline: the next few photos are backed up and rendered at once, while the ones already
                // rendered are added to Photos in small batches, in order, then checked. Step mode: one at a time.
                let todo = j.items.indices.filter { ![.checked, .failed].contains(journal!.items[$0].step) }
                let stepping = j.stepMode == true
                let window = stepping ? 1 : Self.lookahead
                let batchSize = stepping ? 1 : Self.batchSize
                var prepared: [Int: Task<Void, Never>] = [:]
                var ready = Set<Int>()
                func launch(_ k: Int) {
                    guard k < todo.count, prepared[todo[k]] == nil else { return }
                    let i = todo[k]
                    prepared[i] = Task { await self.prepare(i); ready.insert(i) }
                }
                func drain() async { for t in prepared.values { await t.value } }
                let started = Date()
                var doneHere = 0
                var batch: [Int] = []
                func flush() async {
                    guard !batch.isEmpty else { return }
                    await finish(batch)
                    doneHere += batch.count
                    batch = []
                    let left = journal!.items.filter { ![.checked, .failed].contains($0.step) }.count
                    secondsLeft = Date().timeIntervalSince(started) / Double(max(doneHere, 1)) * Double(left)
                }
                for k in 0..<min(window, todo.count) { launch(k) }
                for (k, idx) in todo.enumerated() {
                    if pauseRequested { await flush(); await drain(); journal?.paused = true; save(); return }
                    await prepared[idx]?.value
                    if !stepping { launch(k + window) }
                    batch.append(idx)
                    let nextReady = k + 1 < todo.count && ready.contains(todo[k + 1])
                    if batch.count >= batchSize || !nextReady {
                        await flush()
                        let left = journal!.items.filter { ![.checked, .failed].contains($0.step) }.count
                        if left > 0, stopForStep(stepText(idx) + " Next: the next photo.") { await drain(); return }
                    }
                    if stepping { launch(k + 1) }
                }
                await flush()
                secondsLeft = nil
                journal?.phase = .checking
                save()
                if stopForStep("All photos converted. Next: every copy is checked again.") { return }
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

    /// How many photos are backed up and rendered ahead of the ones being added to Photos. With `batchSize`, at most
    /// 8 RAW backups (about 160 MB) are on disk at once: still "a few photos' worth" (0011 item 5a, S4 #1).
    static let lookahead = 3
    /// How many copies are added to Photos in one change.
    static let batchSize = 5

    private func paths(_ idx: Int) -> (dir: URL, raw: URL, heic: URL)? {
        guard let j = journal else { return nil }
        let dir = workDir(j)
        let item = j.items[idx]
        return (dir, dir.appendingPathComponent("\(idx)-\(item.rawFilename)"), dir.appendingPathComponent("\(idx)-\(item.copyFilename)"))
    }

    private func set(_ idx: Int, _ change: (inout RunJournal.Item) -> Void) {
        guard journal != nil else { return }
        change(&journal!.items[idx])
        save()
    }

    /// Removes a photo's RAW backup and HEIC.
    private func cleanUp(_ idx: Int) {
        guard let p = paths(idx) else { return }
        let fm = FileManager.default
        for u in (try? fm.contentsOfDirectory(at: p.dir, includingPropertiesForKeys: nil)) ?? [] where u.lastPathComponent.hasPrefix("\(idx)-") {
            try? fm.removeItem(at: u)
        }
    }

    /// Steps 1–2 of one photo, from wherever the journal says it got to: the RAW backup (0011 item 5a), then the
    /// HEIC (Apple render, or Photos' rendered edit; 0009, 0011 item 2a). Several photos can be here at once.
    private func prepare(_ idx: Int) async {
        guard let j = journal, let p = paths(idx) else { return }
        try? FileManager.default.createDirectory(at: p.dir, withIntermediateDirectories: true)
        let item = j.items[idx]
        let fm = FileManager.default
        if item.copyID == nil, item.step != .creating, store.keptIDs()?.contains(item.originalID) == true {
            set(idx) { $0.step = .failed; $0.failure = Self.keptReason }
            cleanUp(idx)
            return
        }
        do {
            // An interrupted add to Photos: adopt the copy it made, or make it again. Never two copies.
            if journal!.items[idx].step == .creating {
                if let found = store.findCopy(of: item.originalID, filename: item.copyFilename) {
                    set(idx) { $0.copyID = found; $0.step = .created }
                    return
                }
                set(idx) { $0.step = .backedUp }
            }
            if [.pending, .backingUp].contains(journal!.items[idx].step) || (journal!.items[idx].step == .backedUp && !fm.fileExists(atPath: p.raw.path)) {
                set(idx) { $0.step = .backingUp }
                try await store.exportRAW(of: item.originalID, to: p.raw)
                let needs = store.needsScriptMetadata(item.originalID)
                set(idx) { $0.step = .backedUp; $0.needsScriptMetadata = needs }
            }
            if journal!.items[idx].step == .rendered && !fm.fileExists(atPath: p.heic.path) { set(idx) { $0.step = .backedUp } }
            if journal!.items[idx].step == .backedUp {
                if !fm.fileExists(atPath: p.raw.path) { try await store.exportRAW(of: item.originalID, to: p.raw) }
                let q = journal!.quality
                let heic = p.heic, raw = p.raw, capturedAt = item.creationDate
                if item.hasEdits {
                    let edit = p.dir.appendingPathComponent("\(idx)-edit")
                    try await store.exportRenderedEdit(of: item.originalID, to: edit)
                    try await Task.detached(priority: .userInitiated) { try Renderer.encodeRenderedEdit(edit, quality: q, capturedAt: capturedAt, to: heic) }.value
                } else {
                    try await Task.detached(priority: .userInitiated) { try Renderer.renderRAW(raw, quality: q, capturedAt: capturedAt, to: heic) }.value
                }
                set(idx) { $0.step = .rendered }
            }
        } catch {
            set(idx) { $0.step = .failed; $0.failure = error.localizedDescription }
            cleanUp(idx)
        }
    }

    /// Steps 3–4 of a few photos, in order: the copies in Photos in one change (the journal says "creating" first,
    /// so a crash here is found on resume), then for each: title, caption and keywords, and the first check; its
    /// backup goes once it passes.
    private func finish(_ idxs: [Int]) async {
        guard journal != nil else { return }
        let toCreate = idxs.filter { journal!.items[$0].step == .rendered }
        if !toCreate.isEmpty {
            for i in toCreate { journal!.items[i].step = .creating }
            save()
            let requests = toCreate.compactMap { i -> CopyRequest? in
                guard let p = paths(i) else { return nil }
                let it = journal!.items[i]
                return CopyRequest(originalID: it.originalID, file: p.heic, filename: it.copyFilename)
            }
            var ids: [String]?
            do { ids = try await store.createCopies(requests) } catch {
                // One change failed as a whole: add them one at a time, so one bad photo doesn't skip the others.
                ids = nil
            }
            if quitAfterNextCopy { exit(0) }   // Test lab: a power cut before the journal records the copies
            for (n, i) in toCreate.enumerated() {
                var id = ids?[n]
                if id == nil {
                    do { id = try await store.createCopy(of: requests[n].originalID, file: requests[n].file, filename: requests[n].filename) }
                    catch { set(i) { $0.step = .failed; $0.failure = error.localizedDescription }; cleanUp(i); continue }
                }
                let bytes = ((try? FileManager.default.attributesOfItem(atPath: requests[n].file.path)[.size]) as? NSNumber)?.int64Value
                journal!.items[i].copyID = id
                journal!.items[i].copyBytes = bytes
                journal!.items[i].step = .created
            }
            journal!.lastCopyAt = Date()
            save()
        }
        for i in idxs where journal!.items[i].step == .created {
            guard let copyID = journal!.items[i].copyID else { continue }
            let it = journal!.items[i]
            if it.needsScriptMetadata { store.copyScriptMetadata(from: it.originalID, to: copyID) }
            let problems = store.check(copyID: copyID, against: it.originalID)
            if problems.isEmpty {
                set(i) { $0.step = .checked }
            } else {
                set(i) { $0.step = .failed; $0.failure = problems.joined(separator: "; ") }
            }
            cleanUp(i)
        }
    }

    /// The check again, after the last copy, so anything that changed during the run is caught (S5 #2, 0014).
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

    /// "Delete N originals" can wait for hours after the second check, and a copy can be deleted in Photos meanwhile.
    /// An original still in the library is only offered if its copy passes now (0004 item 2).
    private func recheckBeforeDelete() {
        guard let j = journal else { return }
        let presence = store.presence(of: j.deletable.map(\.originalID))
        for idx in j.items.indices where presence[j.items[idx].originalID] == .inLibrary {
            let it = j.items[idx]
            let problems = it.copyID.map { store.check(copyID: $0, against: it.originalID) } ?? ["The copy is missing"]
            guard !problems.isEmpty else { continue }
            journal!.items[idx].step = .failed
            journal!.items[idx].failure = problems.joined(separator: "; ")
        }
        save()
    }

    static let keptReason = "In your “\(KeepAlbum.title)” album, so it’s kept"

    /// A photo can join the keep album after its copy was made. Its original is never offered for deletion.
    private func dropKept() {
        guard let j = journal, let kept = store.keptIDs() else { return }
        for idx in j.items.indices where !j.items[idx].originalDeleted && kept.contains(j.items[idx].originalID) {
            journal!.items[idx].step = .failed
            journal!.items[idx].failure = Self.keptReason
        }
        save()
    }

    /// Asks once, at once, for every checked original. macOS's dialog is the only confirmation (S6 #1).
    private func requestDelete() async {
        dropKept()
        recheckBeforeDelete()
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
