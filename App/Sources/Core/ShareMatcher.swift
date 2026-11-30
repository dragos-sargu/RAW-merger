import Foundation

/// Finds the originals of photos shared from Photos (0013). Photos shares exported files, so each one is matched to a
/// photo in the gallery by capture time (within a second) and, when several photos share that second, by file name.
/// A file that matches nothing, or more than one photo, is left out: the app never guesses.
enum ShareMatcher {
    struct Result: Equatable {
        var matched: [String] = []      // gallery ids, in the order shared
        var notFound = 0                // no photo with a RAW at that time and name (or in the Shared Library)
        var ambiguous = 0               // several photos fit, and the name didn't settle it
    }

    static func match(_ shared: [SharedPhoto], in items: [LibraryItem]) -> Result {
        var r = Result()
        // Index by whole second, so each lookup only looks at a few photos.
        var bySecond: [Int: [LibraryItem]] = [:]
        var byName: [String: [LibraryItem]] = [:]
        for i in items {
            if let d = i.date { bySecond[Int(d.timeIntervalSince1970.rounded(.down)), default: []].append(i) }
            byName[base(i.rawFilename), default: []].append(i)
        }
        var seen = Set<String>()
        for s in shared {
            var candidates: [LibraryItem] = []
            if let t = s.taken {
                let sec = Int(t.rounded(.down))
                candidates = (sec - 1...sec + 1).flatMap { bySecond[$0] ?? [] }
                    .filter { abs(($0.date?.timeIntervalSince1970 ?? 0) - t) <= 1 }
            }
            if candidates.count > 1 {
                // Several photos that second: the name has to pick exactly one, or it stays ambiguous.
                let named = candidates.filter { base($0.rawFilename) == s.baseName }
                if named.count != 1 { r.ambiguous += 1; continue }
                candidates = named
            } else if candidates.isEmpty && s.taken == nil {
                candidates = byName[s.baseName] ?? []
            }
            switch candidates.count {
            case 1:
                if seen.insert(candidates[0].id).inserted { r.matched.append(candidates[0].id) }
            case 0: r.notFound += 1
            default: r.ambiguous += 1
            }
        }
        return r
    }

    private static func base(_ name: String) -> String { (name as NSString).deletingPathExtension.uppercased() }
}
