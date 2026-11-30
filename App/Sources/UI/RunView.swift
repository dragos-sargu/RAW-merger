import SwiftUI

/// M6 Progress (S4, S5, S6): Convert → Check → Delete originals → Empty Recently Deleted → Done. Only the current
/// step has words and a button (0011 item 3).
struct RunView: View {
    @ObservedObject var app: AppModel
    @ObservedObject var engine: RunEngine

    init(app: AppModel) {
        self.app = app
        self.engine = app.engine
    }

    var body: some View {
        if let j = engine.finished ?? engine.journal {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Converting \(j.total) \(j.total == 1 ? "photo" : "photos")")
                        .font(.system(size: 22, weight: .bold))
                        .padding(.bottom, 20)
                    StepRow(number: 1, title: "Convert", state: state(.converting, j), meta: convertMeta(j)) { convertPanel(j) }
                    StepRow(number: 2, title: "Check", state: state(.checking, j), meta: checkMeta(j)) { checkPanel(j) }
                    StepRow(number: 3, title: "Delete originals", state: state(.deleting, j), meta: deleteMeta(j)) { deletePanel(j) }
                    StepRow(number: 4, title: "Empty Recently Deleted", state: state(.emptying, j), meta: j.phase == .done && j.anyOriginalDeleted ? "Done" : nil) { emptyPanel(j) }
                    if j.phase == .done { donePanel(j).padding(.top, 36) }
                }
                .frame(width: 480, alignment: .leading)
                .frame(maxWidth: .infinity)
                .padding(.top, 110)
                .padding(.bottom, 40)
            }
        }
    }

    // MARK: Step states

    private static let order: [RunJournal.Phase] = [.converting, .checking, .deleting, .emptying, .done]

    private func state(_ step: RunJournal.Phase, _ j: RunJournal) -> StepState {
        let a = Self.order.firstIndex(of: step)!, b = Self.order.firstIndex(of: j.phase)!
        if j.phase == .done, step == .emptying, !j.anyOriginalDeleted { return .skipped }
        if j.phase == .done, step == .deleting, !j.anyOriginalDeleted { return .skipped }
        return a < b ? .done : a == b ? .current : .todo
    }

    private func convertMeta(_ j: RunJournal) -> String? {
        guard j.phase != .converting else { return nil }
        return j.skipped > 0 ? "\(j.items.filter { $0.copyID != nil && $0.step != .failed }.count) converted · \(j.skipped) skipped" : "\(j.converted) converted"
    }

    private func checkMeta(_ j: RunJournal) -> String? {
        guard Self.order.firstIndex(of: j.phase)! > 1 else { return nil }
        let ok = j.items.filter(\.secondCheckPassed).filter { $0.step == .checked }.count
        return ok == j.total ? "All \(ok) OK" : "\(ok) OK"
    }

    private func deleteMeta(_ j: RunJournal) -> String? {
        guard Self.order.firstIndex(of: j.phase)! > 2, j.anyOriginalDeleted else { return nil }
        let n = j.deletedOriginals.count
        return j.phase == .done ? "\(n) deleted" : "\(n) in Recently Deleted"
    }

    // MARK: Panels

    @ViewBuilder private func convertPanel(_ j: RunJournal) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(j.processed)").font(.system(size: 34, weight: .bold)).monospacedDigit()
            Text("of \(j.total)").font(.system(size: 15)).foregroundStyle(.secondary)
        }
        ProgressView(value: Double(j.processed), total: Double(max(j.total, 1)))
            .accessibilityLabel("Photos converted")
        HStack {
            Text(convertStatus(j)).font(.system(size: 13)).foregroundStyle(.secondary)
            Spacer()
            if engine.isDriving {
                Button(engine.isPausing ? "Pausing…" : "Pause") { engine.pause() }.secondaryAction().disabled(engine.isPausing)
            } else {
                Button("Continue") { engine.resume() }.prominentAction()
            }
        }
    }

    private func convertStatus(_ j: RunJournal) -> String {
        var parts: [String] = []
        if !engine.isDriving { parts.append("Paused") }
        else if let s = engine.secondsLeft { parts.append(Self.duration(s)) }
        else { parts.append("Starting…") }
        if j.skipped > 0 { parts.append("\(j.skipped) skipped") }
        return parts.joined(separator: " · ")
    }

    static func duration(_ s: TimeInterval) -> String {
        if s < 60 { return "Less than a minute left" }
        let m = Int((s / 60).rounded())
        if m < 60 { return "About \(m) min left" }
        return "About \(m / 60) h \(m % 60) min left"
    }

    @ViewBuilder private func checkPanel(_ j: RunJournal) -> some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            if let c = engine.checkCountdown {
                Text("Checking again in \(Int(c) / 60):\(String(format: "%02d", Int(c) % 60)), in case Photos brings a RAW back.")
                    .font(.system(size: 13)).foregroundStyle(.secondary).monospacedDigit()
            } else {
                Text("Checking the copies.").font(.system(size: 13)).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder private func deletePanel(_ j: RunJournal) -> some View {
        let n = j.deletable.count
        if j.deleteDeclined {
            Text(engine.deleteMessage ?? "Nothing was deleted. Your originals are as they were.")
                .font(.system(size: 13)).foregroundStyle(.secondary)
            Button("Delete \(n) \(n == 1 ? "original" : "originals")") { engine.retryDelete() }.prominentAction()
        } else {
            Text("Confirm in the macOS dialog. They move to Recently Deleted.")
                .font(.system(size: 13)).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func emptyPanel(_ j: RunJournal) -> some View {
        let n = j.deletedOriginals.count
        Text("In Photos, open Recently Deleted and delete the newest \(n) \(n == 1 ? "item" : "items"). That frees \(j.freedBytes.bytesText).")
            .font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
        HStack(spacing: 10) {
            Button("Open Photos") { AppModel.openPhotos() }.secondaryAction()
            Button("I’ve deleted them") { engine.confirmEmptied() }.prominentAction()
        }
        if let m = engine.emptyMessage {
            Text(m).font(.system(size: 13)).foregroundStyle(.orange)
        }
        Text("Apple doesn’t let apps delete from Recently Deleted. Confirming checks they’re gone.")
            .font(.system(size: 12)).foregroundStyle(.secondary)
    }

    @ViewBuilder private func donePanel(_ j: RunJournal) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(j.anyOriginalDeleted ? "\(j.freedBytes.bytesText) freed" : "Nothing was freed")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(j.anyOriginalDeleted ? Color.green : Color.primary)
            Text(doneNote(j)).font(.system(size: 13)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Done") { app.doneWithRun() }.prominentAction()
        }
    }

    private func doneNote(_ j: RunJournal) -> String {
        var s = ""
        if j.skipped > 0 { s += "\(j.skipped) \(j.skipped == 1 ? "photo was" : "photos were") skipped and kept as they were. " }
        if j.copiesMade > 0 { s += "The copies are in the album “\(ConvertedAlbum.title)”." }
        return s
    }
}

/// One step: a dot (done, current, to do), its name, and a short result once done. The current step shows its panel.
struct StepRow<Panel: View>: View {
    typealias State = StepState
    let number: Int
    let title: String
    let state: State
    let meta: String?
    @ViewBuilder let panel: () -> Panel

    init(number: Int, title: String, state: StepState, meta: String?, @ViewBuilder panel: @escaping () -> Panel) {
        self.number = number
        self.title = title
        self.state = state
        self.meta = meta
        self.panel = panel
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                dot
                Text(title)
                    .font(.system(size: 14, weight: state == .current ? .semibold : .regular))
                    .foregroundStyle(state == .todo || state == .skipped ? .secondary : .primary)
                Spacer()
                if let meta { Text(meta).font(.system(size: 13)).foregroundStyle(.secondary) }
            }
            .frame(height: 44)
            if state == .current {
                VStack(alignment: .leading, spacing: 12) { panel() }
                    .padding(.leading, 34)
                    .padding(.top, 4)
                    .padding(.bottom, 10)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(state == .current ? .isSelected : [])
    }

    @ViewBuilder private var dot: some View {
        ZStack {
            switch state {
            case .done:
                Circle().fill(Color.green)
                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
            case .current:
                Circle().fill(Color.accentColor)
                Text("\(number)").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
            case .todo, .skipped:
                Circle().strokeBorder(Color.secondary.opacity(0.5), lineWidth: 1.5)
                Text(state == .skipped ? "–" : "\(number)").font(.system(size: 11, weight: .bold)).foregroundStyle(.secondary)
            }
        }
        .frame(width: 22, height: 22)
        .accessibilityHidden(true)
    }
}

enum StepState { case done, current, todo, skipped }
