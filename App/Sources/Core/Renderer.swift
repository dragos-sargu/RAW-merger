import Foundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers

/// Turns a RAW (or Photos' rendered edit) into the copy's HEIC file. Works on files only; never touches Photos.
enum Renderer {
    /// The tag every copy carries (0011 item 5b). It also makes sure no copy is byte-identical to a file Photos has
    /// already seen, so Photos can't re-link the RAW (FINDINGS.md, S4 #4).
    static let creatorTool = "RAW Merger"

    /// One Core Image context for every render: making one per photo costs time, and a context is safe to share
    /// between threads. Intermediates aren't cached, since each RAW is rendered once.
    static let context = CIContext(options: [.cacheIntermediates: false])

    enum Failure: LocalizedError {
        case cannotRender, cannotRead, cannotWrite
        var errorDescription: String? {
            switch self {
            case .cannotRender: return "Apple's RAW engine couldn't render this RAW"
            case .cannotRead: return "Couldn't read the edited photo"
            case .cannotWrite: return "Couldn't write the HEIC"
            }
        }
    }

    /// Apple render (0009): `CIRAWFilter` defaults, Display P3, HEIC at `quality`, with the RAW's EXIF, GPS and TIFF.
    static func renderRAW(_ rawURL: URL, quality: Int, to out: URL) throws {
        guard let f = CIRAWFilter(imageURL: rawURL), let img = f.outputImage,
              let cg = context.createCGImage(img, from: img.extent, format: .RGBA8,
                                                 colorSpace: CGColorSpace(name: CGColorSpace.displayP3)) else {
            throw Failure.cannotRender
        }
        try writeHEIC(cg, metadataFrom: rawURL, quality: quality, to: out)
    }

    /// An edited photo's copy is Photos' rendered edit, saved as HEIC at `quality` (0011 item 2a).
    static func encodeRenderedEdit(_ imageURL: URL, quality: Int, to out: URL) throws {
        guard let src = CGImageSourceCreateWithURL(imageURL as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 100_000] as CFDictionary) else { throw Failure.cannotRead }
        try writeHEIC(cg, metadataFrom: imageURL, quality: quality, to: out)
    }

    /// Where the copy keeps the camera's own settings that have no standard place, such as Fujifilm's film simulation.
    static let cameraNamespace = "https://github.com/viorelrj/RAW-merger/ns/camera/1.0/"
    static let cameraPrefix = "rawmerger"
    /// The body's serial number stays out: copies get shared, and it identifies the owner's camera.
    static let skippedFields: Set<String> = ["SerialNumber"]

    /// ImageIO reads these from a camera's maker notes but doesn't write them to a HEIC, so they go in as XMP: lens and
    /// focus fields under `aux`, picture settings under the app's own namespace.
    static func addCameraFields(to m: CGMutableImageMetadata, from meta: [CFString: Any]) {
        func text(_ v: Any) -> String { (v as? [Any])?.map { "\($0)" }.joined(separator: " ") ?? "\(v)" }
        for (k, v) in meta[kCGImagePropertyExifAuxDictionary] as? [String: Any] ?? [:] where !skippedFields.contains(k) {
            if !CGImageMetadataSetValueMatchingImageProperty(m, kCGImagePropertyExifAuxDictionary, k as CFString, v as CFTypeRef) {
                CGImageMetadataSetValueWithPath(m, nil, "aux:\(k)" as CFString, text(v) as CFString)
            }
        }
        let style = meta["{PictureStyle}" as CFString] as? [String: Any] ?? [:]
        guard !style.isEmpty, CGImageMetadataRegisterNamespaceForPrefix(m, cameraNamespace as CFString, cameraPrefix as CFString, nil) else { return }
        for (k, v) in style {
            CGImageMetadataSetValueWithPath(m, nil, "\(cameraPrefix):\(k)" as CFString, text(v) as CFString)
        }
    }

    /// The names of the camera fields in a file's XMP, for the self-test.
    static func cameraFields(_ url: URL) -> Set<String> {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil), let m = CGImageSourceCopyMetadataAtIndex(src, 0, nil),
              let tags = CGImageMetadataCopyTags(m) as? [CGImageMetadataTag] else { return [] }
        return Set(tags.filter { ["aux", cameraPrefix].contains(CGImageMetadataTagCopyPrefix($0) as String? ?? "") }
            .compactMap { CGImageMetadataTagCopyName($0) as String? })
    }

    static func writeHEIC(_ cg: CGImage, metadataFrom source: URL, quality: Int, to out: URL) throws {
        let meta = CGImageSourceCreateWithURL(source as CFURL, nil)
            .flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] } ?? [:]
        var p: [CFString: Any] = [:]
        for k in [kCGImagePropertyExifDictionary, kCGImagePropertyGPSDictionary, kCGImagePropertyTIFFDictionary,
                  kCGImagePropertyIPTCDictionary, kCGImagePropertyExifAuxDictionary] { if let v = meta[k] { p[k] = v } }
        // The pixels are already upright.
        p[kCGImagePropertyOrientation] = 1
        if var t = p[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            t[kCGImagePropertyTIFFOrientation] = 1
            t[kCGImagePropertyTIFFSoftware] = creatorTool
            p[kCGImagePropertyTIFFDictionary] = t
        } else {
            p[kCGImagePropertyTIFFDictionary] = [kCGImagePropertyTIFFOrientation: 1, kCGImagePropertyTIFFSoftware: creatorTool]
        }
        p[kCGImageDestinationLossyCompressionQuality] = Double(quality) / 100

        let tagged = CGImageMetadataCreateMutable()
        CGImageMetadataSetValueWithPath(tagged, nil, "xmp:CreatorTool" as CFString, creatorTool as CFString)
        addCameraFields(to: tagged, from: meta)

        try? FileManager.default.removeItem(at: out)
        guard let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.heic.identifier as CFString, 1, nil) else {
            throw Failure.cannotWrite
        }
        // Pixels and properties first, then the XMP tag merged in by the same destination.
        CGImageDestinationAddImageAndMetadata(dest, cg, tagged, p as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw Failure.cannotWrite }
    }

    /// Reads back the tag, for the check and the self-test.
    static func hasTag(_ url: URL) -> Bool {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let m = CGImageSourceCopyMetadataAtIndex(src, 0, nil),
              let v = CGImageMetadataCopyStringValueWithPath(m, nil, "xmp:CreatorTool" as CFString) else { return false }
        return (v as String) == creatorTool
    }
}
