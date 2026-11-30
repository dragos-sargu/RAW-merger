import Foundation

/// What's selected in the gallery, and how click, shift-click, a month's Select and the keyboard change it (S2 #4).
/// Pure value logic over the gallery order, so the self-test can check it without a window.
struct Selection: Equatable {
    private(set) var ids: Set<String> = []
    /// Where a shift-click or shift-arrow range starts.
    private(set) var anchor: Int?
    /// The keyboard focus, an index in gallery order.
    private(set) var focus: Int?

    var count: Int { ids.count }

    /// Takes photos out of the selection, such as the kept ones.
    mutating func drop(_ gone: Set<String>) { if !ids.isDisjoint(with: gone) { ids.subtract(gone) } }
    func contains(_ id: String) -> Bool { ids.contains(id) }

    /// Click toggles one photo; shift-click selects everything from the last clicked photo to this one.
    mutating func click(_ index: Int, in order: [String], shift: Bool) {
        guard order.indices.contains(index) else { return }
        if shift, let a = anchor, order.indices.contains(a) {
            for i in min(a, index)...max(a, index) { ids.insert(order[i]) }
        } else {
            toggle(order[index])
            anchor = index
        }
        focus = index
    }

    /// A month's Select: selects all its photos, or deselects them when all are already selected.
    mutating func toggleGroup(_ group: [String]) {
        if allSelected(group) { ids.subtract(group) } else { ids.formUnion(group) }
    }

    func allSelected(_ group: [String]) -> Bool { !group.isEmpty && group.allSatisfy(ids.contains) }

    /// Arrow keys move the focus to `target` (see `GridNavigation`); with shift they select from the anchor to it.
    mutating func move(to target: Int, in order: [String], shift: Bool) {
        guard !order.isEmpty else { return }
        let to = min(max(target, 0), order.count - 1)
        if shift {
            if anchor == nil { anchor = focus ?? to }
            for i in min(anchor!, to)...max(anchor!, to) { ids.insert(order[i]) }
        } else {
            anchor = to
        }
        focus = to
    }

    /// Space toggles the focused photo.
    mutating func toggleFocused(in order: [String]) {
        guard let f = focus, order.indices.contains(f) else { return }
        toggle(order[f])
        anchor = f
    }

    mutating func clear() { ids = []; anchor = nil }

    /// Drops ids that are no longer in the gallery (converted, deleted, moved to the Shared Library).
    mutating func keepOnly(_ present: Set<String>) {
        ids.formIntersection(present)
    }

    private mutating func toggle(_ id: String) {
        if ids.contains(id) { ids.remove(id) } else { ids.insert(id) }
    }
}

/// Arrow-key movement in a grid split into months: up and down keep the column and cross into the next or previous
/// month; left and right step through the gallery order.
enum GridNavigation {
    enum Direction { case left, right, up, down }

    /// The flat index to move to from `index`, given each month's photo count and the number of columns.
    static func target(from index: Int, _ dir: Direction, monthSizes: [Int], columns: Int) -> Int {
        let total = monthSizes.reduce(0, +)
        guard total > 0, columns > 0 else { return 0 }
        let i = min(max(index, 0), total - 1)
        switch dir {
        case .left: return max(i - 1, 0)
        case .right: return min(i + 1, total - 1)
        case .up, .down: break
        }
        // Find the month and position.
        var start = 0, m = 0
        while m < monthSizes.count, i >= start + monthSizes[m] { start += monthSizes[m]; m += 1 }
        let k = i - start, col = k % columns, row = k / columns
        let rows = (monthSizes[m] + columns - 1) / columns
        if dir == .down {
            if row + 1 < rows { return start + min(k + columns, monthSizes[m] - 1) }
            var n = m + 1
            while n < monthSizes.count, monthSizes[n] == 0 { n += 1 }
            guard n < monthSizes.count else { return i }
            return start + monthSizes[m] + min(col, monthSizes[n] - 1)   // empty months between add nothing
        } else {
            if row > 0 { return start + k - columns }
            var n = m - 1
            while n >= 0, monthSizes[n] == 0 { n -= 1 }
            guard n >= 0 else { return i }
            let pStart = monthSizes[0..<n].reduce(0, +)
            let pRows = (monthSizes[n] + columns - 1) / columns
            return pStart + min((pRows - 1) * columns + col, monthSizes[n] - 1)
        }
    }
}
