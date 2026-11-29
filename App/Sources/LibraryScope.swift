import Foundation
import Photos
import ObjectiveC

/// Read-only probe: does PhotoKit tell us whether an asset is in the iCloud Shared Library?
/// There is no public API, so this lists PHAsset's private properties with scope/share/library/contributor
/// in their names and counts their values across pairs.  --p2-library-scope -> p2-library-scope.json
enum LibraryScope {
    static func propertyNames() -> [String] {
        var names = Set<String>()
        var cls: AnyClass? = PHAsset.self
        while let c = cls, c != NSObject.self {
            var n: UInt32 = 0
            if let props = class_copyPropertyList(c, &n) {
                for i in 0..<Int(n) { names.insert(String(cString: property_getName(props[i]))) }
                free(props)
            }
            var m: UInt32 = 0
            if let methods = class_copyMethodList(c, &m) {
                for i in 0..<Int(m) {
                    let s = NSStringFromSelector(method_getName(methods[i]))
                    if !s.contains(":") { names.insert(s) }
                }
                free(methods)
            }
            cls = class_getSuperclass(c)
        }
        let keys = ["scope", "share", "contributor", "library", "collaborat"]
        return names.filter { n in keys.contains { n.lowercased().contains($0) } }.sorted()
    }

    static func probe(outputDir: URL) {
        let props = propertyNames()
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let pairs = (try? dec.decode([PairRecord].self, from: Data(contentsOf: outputDir.appendingPathComponent("inventory-pairs.json")))) ?? []
        let assets = PHAsset.fetchAssets(withLocalIdentifiers: pairs.map(\.id), options: nil)
        var counts: [String: [String: Int]] = [:]
        // Only simple scalar getters; anything else is skipped.
        let safe = props.filter { p in
            guard let m = class_getInstanceMethod(PHAsset.self, NSSelectorFromString(p)) else { return false }
            var t = [CChar](repeating: 0, count: 16); method_getReturnType(m, &t, 16)
            return ["c", "B", "i", "s", "q", "Q", "I", "@"].contains(String(cString: t))
        }
        assets.enumerateObjects { a, _, _ in
            for p in safe {
                let v = a.value(forKey: p)
                let s: String
                switch v { case nil: s = "nil"; case let n as NSNumber: s = n.stringValue; case let str as String: s = "string"; _ = str
                           default: s = String(describing: type(of: v!)) }
                counts[p, default: [:]][s, default: 0] += 1
            }
        }
        // Describe the scope properties of the first few Shared Library pairs.
        var samples: [String] = []
        var sharedIDs: [String] = []
        assets.enumerateObjects { a, _, _ in
            guard (a.value(forKey: "participatesInLibraryScope") as? NSNumber)?.boolValue == true else { return }
            sharedIDs.append(a.localIdentifier)
            if samples.count < 3, let sp = a.value(forKey: "libraryScopeProperties") as? NSObject {
                var n: UInt32 = 0
                var parts: [String] = []
                if let props = class_copyPropertyList(type(of: sp), &n) {
                    for i in 0..<Int(n) {
                        let name = String(cString: property_getName(props[i]))
                        parts.append("\(name)=\(String(describing: sp.value(forKey: name) ?? "nil"))")
                    }
                    free(props)
                }
                samples.append("\(a.localIdentifier) \(a.creationDate.map { "\($0)" } ?? "") " + parts.joined(separator: " "))
            }
        }
        struct Out: Codable { let properties: [String]; let valueCounts: [String: [String: Int]]; let pairs: Int; let sharedLibraryPairIDs: [String]; let scopeSamples: [String] }
        Phase2.write(Out(properties: props, valueCounts: counts, pairs: assets.count, sharedLibraryPairIDs: sharedIDs, scopeSamples: samples),
                     to: outputDir.appendingPathComponent("p2-library-scope.json"))
    }
}
