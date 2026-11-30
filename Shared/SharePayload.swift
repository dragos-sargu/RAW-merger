import Foundation
import ImageIO

/// What the Share extension learns about one photo Photos hands it, and how it travels to the app (0013).
/// Photos shares exported files, not the photos themselves, so the app finds each original by capture time and
/// file name. Used by both the app and the extension.
struct SharedPhoto: Codable, Equatable {
    /// File name as Photos exported it, such as "IMG_1234.jpeg".
    var name: String
    /// Capture time from the file's EXIF, as an absolute time (seconds since 1970), when the file has one.
    var taken: Double?
    /// Whether `taken` came with a time-zone offset; without one it was read in this Mac's time zone.
    var hasOffset = false
    var width: Int?
    var height: Int?
    /// The type identifiers Photos offered, for the test-album check.
    var types: [String] = []

    var baseName: String { (name as NSString).deletingPathExtension.uppercased() }
}

enum SharePayload {
    static let scheme = "rawmerger"

    /// rawmerger://share?d=<base64url JSON>
    static func url(_ photos: [SharedPhoto]) -> URL? {
        guard let data = try? JSONEncoder().encode(photos) else { return nil }
        let b64 = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        var c = URLComponents()
        c.scheme = scheme
        c.host = "share"
        c.queryItems = [URLQueryItem(name: "d", value: b64)]
        return c.url
    }

    static func photos(from url: URL) -> [SharedPhoto]? {
        guard url.scheme == scheme, url.host == "share",
              var b64 = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "d" })?.value
        else { return nil }
        b64 = b64.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64) else { return nil }
        return try? JSONDecoder().decode([SharedPhoto].self, from: data)
    }

    /// Reads name, capture time and size from an image file.
    static func describe(file: URL, name: String? = nil, types: [String] = []) -> SharedPhoto {
        var p = SharedPhoto(name: name ?? file.lastPathComponent, types: types)
        guard let src = CGImageSourceCreateWithURL(file as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] else { return p }
        p.width = props[kCGImagePropertyPixelWidth] as? Int
        p.height = props[kCGImagePropertyPixelHeight] as? Int
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        if let s = exif?[kCGImagePropertyExifDateTimeOriginal] as? String {
            let (t, hasOffset) = captureTime(s, subsec: exif?[kCGImagePropertyExifSubsecTimeOriginal] as? String,
                                             offset: exif?["OffsetTimeOriginal" as CFString] as? String)
            p.taken = t
            p.hasOffset = hasOffset
        }
        return p
    }

    /// "2024:03:22 16:55:51", sub-seconds "972", offset "+02:00" → seconds since 1970.
    static func captureTime(_ s: String, subsec: String?, offset: String?) -> (Double?, Bool) {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy:MM:dd HH:mm:ss"
        var hasOffset = false
        if let o = offset, let tz = timeZone(o) { f.timeZone = tz; hasOffset = true } else { f.timeZone = .current }
        guard let d = f.date(from: s) else { return (nil, false) }
        var t = d.timeIntervalSince1970
        if let sub = subsec, !sub.isEmpty, let v = Double("0." + sub.filter(\.isNumber)) { t += v }
        return (t, hasOffset)
    }

    private static func timeZone(_ o: String) -> TimeZone? {
        let sign: Int = o.hasPrefix("-") ? -1 : 1
        let parts = o.trimmingCharacters(in: CharacterSet(charactersIn: "+-")).split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return TimeZone(secondsFromGMT: sign * (parts[0] * 3600 + parts[1] * 60))
    }
}
