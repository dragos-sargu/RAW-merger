import Foundation
import ImageIO

/// `--app-selftest`: checks the app's logic headless, against an in-memory library and the render-test samples in
/// reports/render-lab. Never touches the Photos library. Results: reports/app-selftest.txt.
@MainActor
enum AppSelfTest {
    nonisolated static var requested: Bool { CommandLine.arguments.contains("--app-selftest") }

    private static var lines: [String] = []
    private static var failures = 0

    private static func expect(_ ok: Bool, _ what: String) {
        lines.append((ok ? "ok    " : "FAIL  ") + what)
        if !ok { failures += 1 }
        try? lines.joined(separator: "\n").write(to: LaunchArgs.outputDir.appendingPathComponent("app-selftest.partial.txt"), atomically: true, encoding: .utf8)
    }

    static func run(outputDir: URL) async -> String {
        lines = []; failures = 0
        expect(true, "self-test started")
        selection()
        navigation()
        estimates()
        share()
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("rawmerger-selftest-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        journal(tmp)
        offsets()
        let samples = sampleFiles(outputDir)
        render(samples, tmp)
        await engine(samples, tmp)
        await bar(tmp)
        await keep(samples, tmp)
        try? FileManager.default.removeItem(at: tmp)
        let summary = failures == 0 ? "ALL PASSED (\(lines.count) checks)" : "\(failures) FAILED of \(lines.count)"
        lines.append(summary)
        try? FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        try? lines.joined(separator: "\n").write(to: outputDir.appendingPathComponent("app-selftest.txt"), atomically: true, encoding: .utf8)
        return summary
    }

    // MARK: S2 #4

    static func selection() {
        let order = (0..<10).map { "p\($0)" }
        var s = Selection()
        s.click(2, in: order, shift: false)
        expect(s.ids == ["p2"], "click selects one photo")
        s.click(5, in: order, shift: true)
        expect(s.ids == Set(["p2", "p3", "p4", "p5"]), "shift-click selects the range")
        s.click(3, in: order, shift: false)
        expect(!s.contains("p3") && s.count == 3, "click again deselects")
        s.toggleGroup(["p6", "p7"])
        expect(s.contains("p6") && s.contains("p7"), "month Select selects the month")
        s.toggleGroup(["p6", "p7"])
        expect(!s.contains("p6") && !s.contains("p7"), "month Select on a full month deselects it")
        var k = Selection()
        k.move(to: 0, in: order, shift: false)
        k.toggleFocused(in: order)
        expect(k.ids == ["p0"], "space selects the focused photo")
        k.move(to: 3, in: order, shift: true)
        expect(k.ids == Set(["p0", "p1", "p2", "p3"]), "shift-arrow extends the selection")
        k.keepOnly(["p0", "p1"])
        expect(k.ids == Set(["p0", "p1"]), "photos that left the gallery leave the selection")
    }

    /// 0013: what the Share extension sends, and how the app finds the originals.
    static func share() {
        let photos = [SharedPhoto(name: "IMG_1.jpeg", taken: 1_700_000_000.4, hasOffset: true, width: 10, height: 10, types: ["public.jpeg"])]
        let back = SharePayload.url(photos).flatMap(SharePayload.photos(from:))
        expect(back == photos, "the share link carries the photos to the app unchanged")
        let (t, off) = SharePayload.captureTime("2023:11:14 22:13:20", subsec: "40", offset: "+00:00")
        expect(off && abs((t ?? 0) - 1_700_000_000.4) < 0.001, "the capture time is read with its time zone and fractions")
        let d = Date(timeIntervalSince1970: 1_700_000_000)
        func lib(_ id: String, _ name: String, _ at: Date) -> LibraryItem {
            LibraryItem(id: id, date: at, modified: nil, kind: .pair, rawFilename: name, rawBytes: 1, lossyBytes: 1, hasEdits: false,
                        pixelWidth: 1, pixelHeight: 1, isShared: false)
        }
        let items = [lib("a", "IMG_1.DNG", d), lib("b", "IMG_2.DNG", d), lib("c", "P100.RW2", d.addingTimeInterval(60)), lib("e", "X.DNG", d.addingTimeInterval(500))]
        let r = ShareMatcher.match([
            SharedPhoto(name: "IMG_1.jpeg", taken: d.timeIntervalSince1970 + 0.3),        // same second as b too: the name decides
            SharedPhoto(name: "P100.JPG", taken: d.timeIntervalSince1970 + 60),
            SharedPhoto(name: "Other.jpeg", taken: d.timeIntervalSince1970 + 9999),       // no photo with a RAW then
            SharedPhoto(name: "IMG_9.jpeg", taken: d.timeIntervalSince1970),              // two photos that second, neither named so
            SharedPhoto(name: "X.heic", taken: nil),                                       // no date: the name alone, when unique
        ], in: items)
        expect(r.matched == ["a", "c", "e"], "shared photos are matched by capture time, then by name")
        expect(r.notFound == 1 && r.ambiguous == 1, "a shared photo that fits none, or several, is left out")
    }

    static func navigation() {
        let sizes = [7, 3]   // 4 columns: month A rows [0-3][4-6], month B [7-9]
        expect(GridNavigation.target(from: 1, .down, monthSizes: sizes, columns: 4) == 5, "down within a month")
        expect(GridNavigation.target(from: 3, .down, monthSizes: sizes, columns: 4) == 6, "down to a short last row")
        expect(GridNavigation.target(from: 5, .down, monthSizes: sizes, columns: 4) == 8, "down into the next month keeps the column")
        expect(GridNavigation.target(from: 9, .up, monthSizes: sizes, columns: 4) == 6, "up into the previous month's last row")
        expect(GridNavigation.target(from: 0, .up, monthSizes: sizes, columns: 4) == 0, "up at the top stays")
        expect(GridNavigation.target(from: 9, .right, monthSizes: sizes, columns: 4) == 9, "right at the end stays")
    }

    // MARK: S2 #5

    static func item(_ id: String, raw: Int64 = 20_000_000, lossy: Int64 = 8_000_000, kind: LibraryItem.Kind = .pair,
                     edits: Bool = false, shared: Bool? = false, date: Date = Date()) -> LibraryItem {
        LibraryItem(id: id, date: date, modified: nil, kind: kind, rawFilename: "P\(id).RW2", rawBytes: raw,
                    lossyBytes: kind == .pair ? lossy : 0, hasEdits: edits, pixelWidth: 5184, pixelHeight: 3888, isShared: shared)
    }

    static func estimates() {
        let s = SpaceEstimate.summary([item("1"), item("2", kind: .rawOnly)], quality: 90)
        let copy = Int64(5184.0 * 3888.0 * 0.22)
        expect(s.count == 2, "estimate counts the photos")
        expect(s.iCloudNeeded == 2 * copy, "iCloud needed is the copies' size")
        expect(s.freed == 28_000_000 + 20_000_000 - 2 * copy, "freed is originals minus copies")
        expect(s.macNeeded > s.iCloudNeeded, "Mac needs room for downloads too")
        expect(SpaceEstimate.copyBytes(item("x"), quality: 60) < SpaceEstimate.copyBytes(item("x"), quality: 100), "lower quality, smaller copy")
        let groups = LibraryIndex.group([item("a", date: Date(timeIntervalSince1970: 1_680_000_000)),
                                         item("b", date: Date(timeIntervalSince1970: 1_679_000_000)),
                                         item("c", date: Date(timeIntervalSince1970: 1_670_000_000))])
        expect(groups.count == 2 && groups[0].items.count == 2, "photos group by month")
        let mod = Date(timeIntervalSince1970: 1_700_000_000.123456)
        let cached = LibraryItem(id: "c", date: mod, modified: mod, kind: .pair, rawFilename: "c.RW2", rawBytes: 1, lossyBytes: 1,
                                 hasEdits: false, pixelWidth: 1, pixelHeight: 1, isShared: false)
        let back = (try? JSONEncoder().encode(LibraryIndex.ScanCache(items: [cached], withoutRAW: ["p": mod.timeIntervalSince1970])))
            .flatMap { try? JSONDecoder().decode(LibraryIndex.ScanCache.self, from: $0) }
        expect(back?.items.first?.modified == mod && back?.withoutRAW["p"] == mod.timeIntervalSince1970,
               "the library cache keeps modification dates exactly, so unchanged photos aren't read again")
    }

    // MARK: S4 #7

    static func journal(_ tmp: URL) {
        let store = JournalStore(url: tmp.appendingPathComponent("j/run.json"))
        var j = RunJournal(items: [item("1"), item("2")], quality: 75)
        j.items[0].step = .creating
        do { try store.save(j) } catch { expect(false, "journal saves: \(error)") }
        let back = store.load()
        expect(back == j, "journal reads back what was written")
        expect(back?.quality == 75, "a run records its quality")
        store.remove()
        expect(store.load() == nil, "journal removed")
    }

    // MARK: Time zone

    static func offsets() {
        let t = Date(timeIntervalSince1970: 1_780_000_000)   // 2026-05-28 20:26:40 UTC
        expect(Renderer.exifOffset(local: "2026:05:28 23:26:40", capturedAt: t) == "+03:00", "offset ahead of UTC")
        expect(Renderer.exifOffset(local: "2026:05:28 15:26:40", capturedAt: t) == "-05:00", "offset behind UTC")
        expect(Renderer.exifOffset(local: "2026:05:29 02:11:40", capturedAt: t) == "+05:45", "offset on a quarter hour")
        expect(Renderer.exifOffset(local: "2026:05:28 20:26:40", capturedAt: t) == "+00:00", "offset zero")
        expect(Renderer.exifOffset(local: "2026:05:28 23:26:40", capturedAt: t.addingTimeInterval(0.9)) == "+03:00", "fractions of a second don't matter")
        expect(Renderer.exifOffset(local: "2026:05:28 23:31:00", capturedAt: t) == nil, "no offset when the times don't line up")
        expect(Renderer.exifOffset(local: "2026:05:30 20:26:40", capturedAt: t) == nil, "no offset beyond 14 hours")
        expect(Renderer.exifOffset(local: nil, capturedAt: t) == nil && Renderer.exifOffset(local: "nonsense", capturedAt: t) == nil, "no offset without a readable time")
    }

    // MARK: Render (0009, 0011 item 5b)

    struct Samples { var raw: URL?; var edit: URL? }

    static func sampleFiles(_ outputDir: URL) -> Samples {
        let root = outputDir.appendingPathComponent("render-lab")
        var s = Samples()
        for d in (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
            let files = (try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []
            if s.raw == nil, let r = files.first(where: { $0.lastPathComponent.lowercased().hasPrefix("original.") && $0.pathExtension.lowercased() == "rw2" }) { s.raw = r }
            if s.edit == nil, let c = files.first(where: { $0.lastPathComponent.hasPrefix("camera.") }) { s.edit = c }
        }
        if s.raw == nil {
            for d in (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] {
                if let r = ((try? FileManager.default.contentsOfDirectory(at: d, includingPropertiesForKeys: nil)) ?? []).first(where: { $0.lastPathComponent.hasPrefix("original.") }) { s.raw = r; break }
            }
        }
        return s
    }

    static func render(_ samples: Samples, _ tmp: URL) {
        guard let raw = samples.raw else { expect(false, "no RAW sample in reports/render-lab (run --render-samples first)"); return }
        let out = tmp.appendingPathComponent("copy.HEIC")
        do {
            try Renderer.renderRAW(raw, quality: 90, to: out)
            expect(true, "Apple render writes a HEIC")
        } catch { expect(false, "Apple render: \(error)"); return }
        expect(Renderer.hasTag(out), "the copy carries the RAW Merger XMP tag")
        let props = CGImageSourceCreateWithURL(out as CFURL, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] } ?? [:]
        let exif = props[kCGImagePropertyExifDictionary] as? [CFString: Any]
        let rawProps = CGImageSourceCreateWithURL(raw as CFURL, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] } ?? [:]
        let rawExif = rawProps[kCGImagePropertyExifDictionary] as? [CFString: Any]
        expect(exif?[kCGImagePropertyExifDateTimeOriginal] as? String == rawExif?[kCGImagePropertyExifDateTimeOriginal] as? String && exif?[kCGImagePropertyExifDateTimeOriginal] != nil,
               "the copy keeps the RAW's capture date")
        expect((props[kCGImagePropertyGPSDictionary] != nil) == (rawProps[kCGImagePropertyGPSDictionary] != nil), "GPS carried over when the RAW has it")
        let tiff = props[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        expect(tiff?[kCGImagePropertyTIFFModel] as? String == (rawProps[kCGImagePropertyTIFFDictionary] as? [CFString: Any])?[kCGImagePropertyTIFFModel] as? String,
               "camera model carried over")
        expect((props[kCGImagePropertyOrientation] as? Int ?? 1) == 1, "pixels are upright")
        // The time zone: the copy's offset puts the camera's local time at the moment Photos has.
        let local = rawExif?[kCGImagePropertyExifDateTimeOriginal] as? String
        let utc = DateFormatter()
        utc.locale = Locale(identifier: "en_US_POSIX"); utc.timeZone = TimeZone(secondsFromGMT: 0); utc.dateFormat = "yyyy:MM:dd HH:mm:ss"
        if let local, let asUTC = utc.date(from: local) {
            let zoned = tmp.appendingPathComponent("zoned.HEIC")
            try? Renderer.renderRAW(raw, quality: 60, capturedAt: asUTC.addingTimeInterval(-2 * 3600), to: zoned)
            let z = (CGImageSourceCreateWithURL(zoned as CFURL, nil).flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] } ?? [:])[kCGImagePropertyExifDictionary] as? [CFString: Any]
            let had = rawExif?[kCGImagePropertyExifOffsetTimeOriginal] as? String
            expect(z?[kCGImagePropertyExifOffsetTimeOriginal] as? String == had ?? "+02:00", "the copy has the capture time's offset, or the one the RAW already had")
            expect(z?[kCGImagePropertyExifDateTimeOriginal] as? String == local, "adding the offset doesn't change the capture time")
        }
        let rawData = try? Data(contentsOf: raw), copyData = try? Data(contentsOf: out)
        expect(rawData != copyData, "the copy is not byte-identical to the RAW")
        let lowQ = tmp.appendingPathComponent("q60.HEIC")
        try? Renderer.renderRAW(raw, quality: 60, to: lowQ)
        let size = { (u: URL) in ((try? FileManager.default.attributesOfItem(atPath: u.path)[.size]) as? NSNumber)?.int64Value ?? 0 }
        expect(size(lowQ) > 0 && size(lowQ) < size(out), "quality 60 is smaller than 90")
        quality(raw, tmp)
        if let edit = samples.edit {
            let e = tmp.appendingPathComponent("edit.HEIC")
            do { try Renderer.encodeRenderedEdit(edit, quality: 90, to: e); expect(Renderer.hasTag(e), "an edited photo's copy is a tagged HEIC") }
            catch { expect(false, "edited photo encode: \(error)") }
        }
    }

    /// S9: each crop is its own HEIC, the crops really differ from the original, and the default spot has detail.
    static func quality(_ raw: URL, _ tmp: URL) {
        let dir = tmp.appendingPathComponent("quality")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let levels = try? QualityPreview.render(raw, dir: dir), levels.count == 5 else { expect(false, "quality samples render"); return }
        expect(Set(levels.dropFirst().map(\.bytes)).count == 4 && levels[1].bytes < levels[4].bytes, "each quality is its own file, smaller at 60 than at 100")
        let side = 240
        let spot = QualityPreview.detailSpot(levels[0].image, side: side)
        func crop(_ img: CGImage) -> [UInt8]? {
            let x = min(max(Int(spot.x * Double(img.width)) - side / 2, 0), img.width - side)
            let y = min(max(Int(spot.y * Double(img.height)) - side / 2, 0), img.height - side)
            return img.cropping(to: CGRect(x: x, y: y, width: side, height: side)).flatMap(RenderLabModel.pixels)
        }
        func diff(_ a: [UInt8], _ b: [UInt8]) -> Double {
            var s = 0; for i in stride(from: 0, to: min(a.count, b.count), by: 4) { s += abs(Int(a[i]) - Int(b[i])) + abs(Int(a[i+1]) - Int(b[i+1])) + abs(Int(a[i+2]) - Int(b[i+2])) }
            return Double(s) / Double(a.count / 4 * 3)
        }
        if let o = crop(levels[0].image) {
            let d = levels.dropFirst().compactMap { crop($0.image).map { diff(o, $0) } }
            lines.append(String(format: "info  mean difference from the original at the default spot: 60 %.2f · 75 %.2f · 90 %.2f · 100 %.2f (of 255)", d[0], d[1], d[2], d[3]))
            expect(d.count == 4 && d[0] > d[2] && d[2] > d[3], "lower quality differs more from the original")
        }
        // A photo that is flat except one textured corner: the spot lands in the texture.
        let w = 800, h = 600
        var px = [UInt8](repeating: 128, count: w * h)
        for y in 300..<600 { for x in 400..<800 where (x + y) % 2 == 0 { px[y * w + x] = 250 } }
        let synth = CGContext(data: &px, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                              bitmapInfo: CGImageAlphaInfo.none.rawValue)?.makeImage()
        if let synth {
            let p = QualityPreview.detailSpot(synth, side: 160)
            expect(p.x > 0.5 && p.y > 0.5, "the default spot is where the detail is (bottom right in the test image)")
        }
    }

    // MARK: S4–S7 with an in-memory library

    static func makeEngine(_ store: FakePhotoStore, _ dir: URL) -> RunEngine {
        let nd = NextDayStore(url: dir.appendingPathComponent("next.json"))
        let e = RunEngine(store: store, journals: JournalStore(url: dir.appendingPathComponent("run.json")),
                          workRoot: dir.appendingPathComponent("Backup"), nextDay: nd)
        e.checkDelay = 0
        e.emptyPollInterval = 0.01
        return e
    }

    static func engine(_ samples: Samples, _ tmp: URL) async {
        guard let raw = samples.raw else { return }
        // Happy path, with one failing export and one copy whose RAW comes back.
        let dir = tmp.appendingPathComponent("run1")
        let store = FakePhotoStore()
        store.sampleRAW = raw
        store.sampleEdit = samples.edit
        for id in ["a", "b", "c", "d"] { store.addOriginal(id) }
        store.photos["a"]?.favorite = true
        store.failExport = ["b"]
        store.relinkRAW = ["c"]
        store.scriptMetadata = ["a"]
        store.declineNextDelete = true
        let e = makeEngine(store, dir)
        e.start([item("a"), item("b"), item("c"), item("d", edits: samples.edit != nil)], quality: 90)
        await waitIdle(e)
        let j = e.journal
        expect(j?.phase == .deleting && j?.deleteDeclined == true, "cancelling macOS's dialog leaves the run waiting on Delete originals")
        expect(store.deleteCalls.first.map(Set.init) == Set(["a", "d"]), "only originals whose copy passed are offered for deletion")
        expect(j?.items.first { $0.originalID == "b" }?.step == .failed, "a photo that fails is skipped")
        expect(j?.items.first { $0.originalID == "c" }?.step == .failed, "a copy whose RAW came back fails the check")
        expect(store.photos["b"]?.presence == .inLibrary && store.photos["c"]?.presence == .inLibrary, "skipped originals are left alone")
        let copyA = j?.items.first { $0.originalID == "a" }?.copyID
        expect(copyA.flatMap { store.photos[$0]?.favorite } == true, "a favourite original's copy is a favourite")
        if let copyA {
            store.photos[copyA]?.favorite = false
            expect(store.check(copyID: copyA, against: "a").contains("Different favourite"), "the check catches a lost favourite")
            store.photos[copyA]?.favorite = true
        }
        expect(store.scriptCopies.count == 1, "title, caption and keywords copied only where there are some")
        let backups = (try? FileManager.default.contentsOfDirectory(atPath: dir.appendingPathComponent("Backup/\(j!.id.uuidString)").path)) ?? []
        expect(backups.isEmpty, "RAW backups are deleted once each copy passes or fails")
        e.retryDelete()
        await waitIdle(e, until: { $0.journal?.phase == .emptying })
        expect(e.journal?.phase == .emptying, "Delete N originals asks again and moves on")
        expect(store.deleteCalls.count == 2 && Set(store.deleteCalls[1]) == ["a", "d"], "the retry deletes the same checked originals")
        e.confirmEmptied()
        expect(e.emptyMessage == "2 are still in Recently Deleted.", "I've deleted them says how many are still there")
        store.emptyRecentlyDeleted()
        e.confirmEmptied()
        expect(e.finished?.phase == .done, "the run is done once they're gone")
        expect((e.finished?.freedBytes ?? 0) > 0, "Done shows the space freed")
        e.finish()
        expect(e.journal == nil && !FileManager.default.fileExists(atPath: dir.appendingPathComponent("run.json").path), "Done clears the journal")
        expect(e.nextDay.checks.count == 1 && e.nextDay.checks[0].pairs.count == 2, "the run is kept for the next-day check")

        // Next-day check (S7): an original came back.
        let copyOfA = e.nextDay.checks[0].pairs.first { $0.originalID == "a" }!.copyID
        store.photos["a"]?.presence = .inLibrary
        e.nextDay.runDue(store: store, now: Date().addingTimeInterval(25 * 3600), notify: false)
        expect(e.nextDay.problem?.originalsBack == ["a"], "the next-day check finds an original that came back")
        store.photos["a"]?.presence = .gone
        e.nextDay.dismiss()
        store.photos[copyOfA]?.hasRAW = false
        e.nextDay.runDue(store: store, now: Date().addingTimeInterval(25 * 3600), notify: false)
        expect(e.nextDay.problem == nil, "nothing is shown when all is well")

        // Resume after a crash while adding a copy to Photos: the copy it made is adopted, not made twice.
        let dir2 = tmp.appendingPathComponent("run2")
        let s2 = FakePhotoStore(); s2.sampleRAW = raw
        s2.addOriginal("x"); s2.addOriginal("y")
        var crashed = RunJournal(items: [item("x"), item("y")], quality: 90)
        crashed.items[0].step = .creating
        s2.photos["copy-made-before-crash"] = .init(date: s2.photos["x"]?.date, hasRAW: false, copyOf: "x", filename: crashed.items[0].copyFilename)
        try? JournalStore(url: dir2.appendingPathComponent("run.json")).save(crashed)
        let e2 = makeEngine(s2, dir2)
        expect(e2.needsBanner, "an unfinished run shows the banner on launch")
        e2.resume()
        await waitIdle(e2, until: { $0.journal?.phase == .emptying })
        e2.pause()
        await waitIdle(e2)
        expect(e2.journal?.items[0].copyID == "copy-made-before-crash" && s2.createCalls == 1, "resume adopts the half-made copy and converts nothing twice")
        expect(e2.journal?.phase == .emptying, "resume carries on to the end")

        // Undo after originals were deleted: they must be recovered first.
        let undo1 = await e2.undo()
        expect(undo1 == .needsRecovery(originals: 2), "Undo asks to recover deleted originals first")
        s2.photos["x"]?.presence = .inLibrary; s2.photos["y"]?.presence = .inLibrary
        let undo2 = await e2.undo()
        expect(undo2 == .undone(copies: 2), "Undo deletes this run's copies")
        expect(s2.photos["x"]?.presence == .inLibrary, "Undo leaves the originals as they were")
        expect(e2.journal == nil, "Undo clears the run")

        // Test lab step-by-step mode: stops after each photo and before each step; deletes nothing until the end.
        let dir4 = tmp.appendingPathComponent("run4")
        let s4 = FakePhotoStore(); s4.sampleRAW = raw
        s4.addOriginal("m"); s4.addOriginal("n")
        let e4 = makeEngine(s4, dir4)
        e4.start([item("m"), item("n")], quality: 90, stepMode: true)
        await waitIdle(e4)
        expect(e4.journal?.processed == 1 && e4.journal?.paused == true && e4.stoppedAt?.hasPrefix("Photo 1 of 2") == true, "step mode stops after the first photo")
        e4.resume(); await waitIdle(e4)
        expect(e4.journal?.phase == .checking && e4.stoppedAt?.hasPrefix("All photos converted") == true, "step mode stops before the check")
        e4.resume(); await waitIdle(e4)
        expect(e4.journal?.phase == .deleting && s4.deleteCalls.isEmpty, "step mode stops before macOS's delete dialog")
        e4.resume(); await waitIdle(e4, until: { $0.journal?.phase == .emptying })
        expect(s4.deleteCalls.count == 1 && Set(s4.deleteCalls[0]) == ["m", "n"], "the next step asks to delete the checked originals")
        e4.pause(); await waitIdle(e4)
        let s4Journal = JournalStore(url: dir4.appendingPathComponent("run.json")).load()
        expect(s4Journal?.stepMode == true, "step mode survives a relaunch")

        // The pipeline: several photos rendered at once, copies added to Photos in batches, each made once.
        let dir5 = tmp.appendingPathComponent("run5")
        let s5 = FakePhotoStore(); s5.sampleRAW = raw
        let ids5 = (0..<14).map { "b\($0)" }
        for id in ids5 { s5.addOriginal(id) }
        let e5 = makeEngine(s5, dir5)
        e5.start(ids5.map { item($0) }, quality: 90)
        await waitIdle(e5, until: { $0.journal?.phase == .deleting || $0.journal?.phase == .emptying })
        e5.pause(); await waitIdle(e5)
        expect(s5.createCalls == 14 && (e5.journal?.converted ?? 0) == 14, "every photo gets exactly one copy through the pipeline")
        expect((s5.batchSizes.max() ?? 0) > 1, "copies are added to Photos several at a time (batches: \(s5.batchSizes))")
        expect(Set(e5.journal?.items.compactMap(\.copyID) ?? []).count == 14, "each copy belongs to its own original")

        // A copy deleted in Photos after the second check, while "Delete N originals" waits: its original is kept.
        let dir6 = tmp.appendingPathComponent("run6")
        let s6 = FakePhotoStore(); s6.sampleRAW = raw
        s6.addOriginal("g"); s6.addOriginal("h")
        s6.declineNextDelete = true
        let e6 = makeEngine(s6, dir6)
        e6.start([item("g"), item("h")], quality: 90)
        await waitIdle(e6)
        if let copyG = e6.journal?.items.first(where: { $0.originalID == "g" })?.copyID { s6.photos[copyG]?.presence = .gone }
        e6.retryDelete()
        await waitIdle(e6, until: { $0.journal?.phase == .emptying })
        expect(s6.deleteCalls.last == ["h"] && s6.photos["g"]?.presence == .inLibrary, "an original whose copy was deleted meanwhile is kept")
        expect(e6.journal?.items.first { $0.originalID == "g" }?.step == .failed, "and it is counted as skipped")
        e6.pause(); await waitIdle(e6)

        // Pause stops after the current photo.
        let dir3 = tmp.appendingPathComponent("run3")
        let s3 = FakePhotoStore(); s3.sampleRAW = raw
        for id in ["p", "q", "r"] { s3.addOriginal(id) }
        let e3 = makeEngine(s3, dir3)
        e3.start([item("p"), item("q"), item("r")], quality: 90)
        e3.pause()
        await waitIdle(e3)
        expect(e3.journal?.paused == true && (e3.journal?.processed ?? 3) < 3, "Pause stops after the current photo")
        expect(s3.deleteCalls.isEmpty, "nothing is deleted while converting")
        let undo3 = await e3.undo()
        expect(undo3 == .undone(copies: e3.journal?.copiesMade ?? s3.createCalls), "Undo before deletion removes only copies")
        expect(s3.deleteCalls.flatMap { $0 }.allSatisfy { $0.hasPrefix("copy-") }, "Undo never deletes an original")
    }

    static func waitIdle(_ e: RunEngine, until: ((RunEngine) -> Bool)? = nil) async {
        for _ in 0..<600 {
            try? await Task.sleep(for: .milliseconds(50))
            if let until { if until(e) { return } } else if !e.isDriving { return }
        }
    }

    // MARK: The keep album

    static func scratchDefaults() -> UserDefaults { UserDefaults(suiteName: "rawmerger-selftest-\(UUID().uuidString)")! }

    static func keep(_ samples: Samples, _ tmp: URL) async {
        expect(KeepAlbum.matches(" raw ") && KeepAlbum.matches("RAW") && !KeepAlbum.matches("RAW pairs") && !KeepAlbum.matches(nil), "the keep album is named RAW, whatever the case")
        let store = FakePhotoStore()
        let app = AppModel(store: store, root: tmp.appendingPathComponent("keep"), defaults: scratchDefaults())
        app.library.show([item("k1", date: Date()), item("k2", date: Date().addingTimeInterval(-60))])
        app.askToKeepOnce()
        expect(app.keepPrompt == .firstLaunch, "without a keep album, the app asks for one")
        app.closeKeepPrompt(); app.askToKeepOnce()
        expect(app.keepPrompt == nil, "it asks on launch only once")
        app.selection.toggleGroup(app.order)
        app.convert()
        expect(app.keepPrompt == .beforeConvert && app.engine.journal == nil, "Convert asks while there is no keep album")
        try? await app.createKeepAlbum()
        expect(app.keptIDs == [], "creating the keep album works from the sheet")
        app.convert()
        expect(app.keepPrompt == .beforeConvert && app.engine.journal == nil, "Convert asks while the keep album is empty")
        store.kept = ["k1"]
        app.library.show([item("k1", date: Date()), item("k2", date: Date().addingTimeInterval(-60))])
        expect(app.order == ["k1", "k2"], "photos in the keep album stay in the gallery")
        expect(app.selection.ids == ["k2"], "a photo that joins the keep album leaves the selection")
        app.selection.clear()
        app.selection.click(0, in: app.order, shift: false)
        expect(app.selection.count == 0, "a kept photo can't be clicked into the selection")
        app.selection.click(1, in: app.order, shift: false); app.selection.click(0, in: app.order, shift: true)
        expect(app.selection.ids == ["k2"], "shift-click skips kept photos")
        app.selection.clear(); app.selection.toggleGroup(app.order)
        expect(app.selection.ids == ["k2"], "a month's Select skips kept photos")
        app.selection.move(to: 0, in: app.order, shift: false); app.selection.toggleFocused(in: app.order)
        expect(!app.selection.contains("k1"), "the space bar can't select a kept photo")
        app.convertWithoutKeeping()
        expect(app.keepPrompt == nil, "Convert without keeping any stops asking")
        await waitIdle(app.engine)

        guard let raw = samples.raw else { return }
        let s = FakePhotoStore(); s.sampleRAW = raw
        for id in ["a", "b", "c"] { s.addOriginal(id) }
        s.kept = ["a"]; s.declineNextDelete = true
        let e = makeEngine(s, tmp.appendingPathComponent("keeprun"))
        e.start([item("a"), item("b"), item("c")], quality: 90)
        await waitIdle(e)
        expect(e.journal?.items.map(\.originalID) == ["b", "c"], "a run never includes a photo in the keep album")
        s.kept = ["a", "b"]
        e.retryDelete()
        await waitIdle(e, until: { $0.journal?.phase == .emptying })
        expect(s.deleteCalls.last == ["c"] && s.photos["b"]?.presence == .inLibrary, "a photo that joins the keep album mid-run is not deleted")
        e.pause(); await waitIdle(e)
        let r = FakePhotoStore(); r.sampleRAW = raw; r.addOriginal("z"); r.kept = ["z"]
        let dir = tmp.appendingPathComponent("keepresume")
        try? JournalStore(url: dir.appendingPathComponent("run.json")).save(RunJournal(items: [item("z")], quality: 90))
        let er = makeEngine(r, dir)
        er.resume(); await waitIdle(er)
        expect(r.createCalls == 0 && r.deleteCalls.isEmpty, "a photo that joins before its turn is not converted")
        let nd = NextDayStore(url: tmp.appendingPathComponent("keepnext.json"))
        nd.add(NextDayCheck(runID: UUID(), due: Date(), pairs: [.init(originalID: "a", copyID: "b")]))
        s.photos["b"]?.hasRAW = false
        nd.runDue(store: s, now: Date().addingTimeInterval(60), notify: false)
        let before = s.deleteCalls.flatMap { $0 }.filter { $0 == "a" }.count
        _ = await nd.deleteOriginalsAgain(store: s)
        expect(nd.problem == nil && s.deleteCalls.flatMap { $0 }.filter { $0 == "a" }.count == before, "the next-day Delete again leaves kept photos alone")
    }

    // MARK: S2 #5–7

    static func bar(_ tmp: URL) async {
        let app = AppModel(store: FakePhotoStore(), root: tmp.appendingPathComponent("app"), defaults: scratchDefaults())
        app.library.show((0..<501).map { item("i\($0)") })
        app.selection.toggleGroup(app.order)
        expect(app.bar(macFree: 1 << 40).blocked == "Up to 500 at a time", "over 500 disables Convert")
        app.selection.clear()
        app.selection.toggleGroup(Array(app.order.prefix(10)))
        expect(app.bar(macFree: 1 << 40).blocked == nil, "10 photos can start")
        expect(app.bar(macFree: 1_000).blocked?.hasPrefix("Needs") == true, "not enough disk says why in one line")
        app.library.show([item("s1", shared: true), item("s2")])
        expect(app.order == ["s2"], "Shared Library photos are not shown")
        app.library.show([item("u1", shared: nil)])
        app.selection.toggleGroup(app.order)
        expect(app.bar(macFree: 1 << 40).blocked?.contains("Shared Library") == true, "converting is off when the Shared Library flag is unknown")
    }
}
