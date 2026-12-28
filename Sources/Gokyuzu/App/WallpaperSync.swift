// Gökyüzü — optional real wallpaper / lock screen sync.
// Saves the user's original wallpaper before the first change and restores it when turned off or on quit.
// A picture that is neither ours nor the saved original is the user's own choice and is never replaced.
//
// Every Space has its own wallpaper, but macOS only lets us see and set the one that is open. So the name of
// each picture we make says which original it stands for (wallpaper-<screen>-o<original>-<time>.png): whatever
// Space it is found on later, the right one can be put back.

import AppKit
import ImageIO
import UniformTypeIdentifiers

struct WallpaperScreen {
    var id: String              // NSScreen.stableID
    var legacyID: String        // display number, the key used before 1.3
    var pixelSize: CGSize
    var scale: Double = 1
}

/// The system calls, separate so the logic can be tested without touching a real wallpaper.
protocol WallpaperHost {
    var screens: [WallpaperScreen] { get }
    func image(on id: String) -> URL?
    func options(on id: String) -> [NSWorkspace.DesktopImageOptionKey: Any]
    func setImage(_ url: URL, options: [NSWorkspace.DesktopImageOptionKey: Any], on id: String) throws
}

private struct SystemWallpaperHost: WallpaperHost {
    var screens: [WallpaperScreen] {
        NSScreen.screens.map { s in
            WallpaperScreen(id: s.stableID, legacyID: String(s.displayID),
                            pixelSize: CGSize(width: (s.frame.width * s.backingScaleFactor).rounded(),
                                              height: (s.frame.height * s.backingScaleFactor).rounded()),
                            scale: s.backingScaleFactor)
        }
    }
    private func screen(_ id: String) -> NSScreen? { NSScreen.screens.first { $0.stableID == id } }

    func image(on id: String) -> URL? { screen(id).flatMap(NSWorkspace.shared.desktopImageURL) }
    func options(on id: String) -> [NSWorkspace.DesktopImageOptionKey: Any] {
        screen(id).flatMap(NSWorkspace.shared.desktopImageOptions) ?? [:]
    }
    func setImage(_ url: URL, options: [NSWorkspace.DesktopImageOptionKey: Any], on id: String) throws {
        guard let screen = screen(id) else { return }
        try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: options)
    }
}

final class WallpaperSync {
    static let interval: TimeInterval = 10 * 60
    private static let originalsKey = "wallpaperOriginals"
    private static let shownKey = "wallpaperShown"

    /// Snapshot + settings provider (current real time, not the scrubbed one).
    var makeSnapshot: () -> (SkySnapshot, RenderSettings)?

    private let host: WallpaperHost
    private let directory: URL
    private let renderQueue = DispatchQueue(label: "com.gokyuzu.wallpaper", qos: .utility)
    private var renderID = 0
    private var timer: Timer?
    private var latest: [String: URL] = [:]             // screen → newest picture
    private var active: [String: String] = [:]          // screen → id of the original being replaced
    private var knownScreens: [String: CGSize] = [:]
    private(set) var isActive = false
    /// Nobody sees the screens (asleep, locked): no pictures are made, and one is made right after.
    var isPaused = false { didSet { if oldValue && !isPaused { update() } } }

    private struct Original: Codable {
        var url: String
        var scaling: Int?
        var allowClipping: Bool?
        var fillColor: Data?

        /// Same picture and options → same id, also after a restart.
        var id: String {
            var h: UInt64 = 0xcbf29ce484222325
            let color = fillColor?.base64EncodedString() ?? ""
            for b in "\(url)|\(scaling ?? -1)|\(allowClipping.map(String.init) ?? "")|\(color)".utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
            return "o" + String(h, radix: 16)
        }
    }

    init(host: WallpaperHost? = nil, directory: URL = WallpaperSync.defaultDirectory,
         makeSnapshot: @escaping () -> (SkySnapshot, RenderSettings)?) {
        self.host = host ?? SystemWallpaperHost()
        self.directory = directory
        self.makeSnapshot = makeSnapshot
    }

    static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Gokyuzu", isDirectory: true)
    }

    // MARK: On / off

    func start() {
        guard !isActive else { return }
        isActive = true
        saveOriginals(replacingOld: true)
        update()
        let t = Timer(timeInterval: Self.interval, repeats: true) { [weak self] _ in self?.update() }
        t.tolerance = 30
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        isActive = false
        renderID += 1
        restoreOriginals(onlyOurs: false)
        active = [:]
    }

    /// While sync is off: put the original back wherever one of our pictures is still showing — after a crash,
    /// on a screen that was unplugged or on another Space. Originals are kept for exactly that.
    func restoreLeftovers() {
        if !isActive { restoreOriginals(onlyOurs: true) }
    }

    /// macOS reports many things as a screen change; only a new screen or size needs a new picture.
    func screensChanged() {
        guard isActive else { restoreLeftovers(); return }
        let now = sizes(host.screens)
        guard now != knownScreens else { return }
        saveOriginals(replacingOld: false)
        update()
    }

    /// Each Space has its own wallpaper: bring the one just opened up to date.
    func spaceChanged() {
        guard isActive else { restoreLeftovers(); return }
        for screen in host.screens {
            if let url = latest[screen.id], stamp(host.image(on: screen.id)) != stamp(url) { show(url, on: screen) }
        }
    }

    // MARK: Rendering

    /// Renders and writes off the main thread (about a quarter of a second per screen), then sets the pictures.
    func update() {
        guard isActive, !isPaused, let (snapshot, settings) = makeSnapshot() else { return }
        let screens = host.screens
        knownScreens = sizes(screens)
        renderID += 1
        let id = renderID, dir = directory, active = active
        let stamp = Int(Date().timeIntervalSince1970 * 1000)    // macOS caches by path: always a new name
        renderQueue.async { [weak self] in
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var made: [(WallpaperScreen, URL)] = []
            for screen in screens {
                autoreleasepool {
                    let url = dir.appendingPathComponent(Self.fileName(screen.id, active[screen.id], stamp))
                    if let image = SkyImageRenderer.render(size: screen.pixelSize, snapshot: snapshot, settings: settings,
                                                            pxScale: screen.scale),
                       Self.writePNG(image, to: url) { made.append((screen, url)) }
                }
            }
            DispatchQueue.main.async {
                guard let self, self.isActive, id == self.renderID else {
                    made.forEach { try? FileManager.default.removeItem(at: $0.1) }
                    return
                }
                for (screen, url) in made {
                    self.latest[screen.id] = url
                    self.show(url, on: screen)
                }
                self.deleteOldPictures()
            }
        }
    }

    private func show(_ url: URL, on screen: WallpaperScreen) {
        guard let current = host.image(on: screen.id) else { return }
        let picture: URL
        if isGenerated(current) {
            // This Space may stand for another original than the picture was made for: same pixels, other name.
            picture = named(url, for: originalID(current) ?? active[screen.id], screen: screen)
        } else if let o = active[screen.id].flatMap({ loadOriginals()[$0] }), URL(string: o.url).map({ isSame(current, $0) }) ?? false {
            // `url` can be from before sync was last turned off, when another Space was open.
            picture = named(url, for: active[screen.id], screen: screen)
        } else {
            return     // the user's own choice
        }
        do {
            try host.setImage(picture, options: [.imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                                                 .allowClipping: true], on: screen.id)
            replaced(current, with: picture)
        } catch {
            NSLog("Gökyüzü: duvar kâğıdı ayarlanamadı: \(error.localizedDescription)")
        }
    }

    // MARK: File names

    private static func fileName(_ screen: String, _ original: String?, _ stamp: Int) -> String {
        "wallpaper-\(screen)-\(original.map { $0 + "-" } ?? "")\(stamp).png"
    }

    private func nameParts(_ url: URL?) -> [Substring] {
        url?.deletingPathExtension().lastPathComponent.split(separator: "-") ?? []
    }

    private func stamp(_ url: URL?) -> Substring? { nameParts(url).last }

    /// nil for pictures made before 1.3 (their original is stored under the screen).
    private func originalID(_ url: URL) -> String? {
        nameParts(url).dropLast().last.flatMap { $0.hasPrefix("o") ? String($0) : nil }
    }

    private func named(_ url: URL, for original: String?, screen: WallpaperScreen) -> URL {
        guard let original, original != originalID(url), let t = stamp(url).flatMap({ Int($0) }) else { return url }
        let other = directory.appendingPathComponent(Self.fileName(screen.id, original, t))
        if !FileManager.default.fileExists(atPath: other.path) { try? FileManager.default.linkItem(at: url, to: other) }
        return FileManager.default.fileExists(atPath: other.path) ? other : url
    }

    private func sizes(_ screens: [WallpaperScreen]) -> [String: CGSize] {
        Dictionary(screens.map { ($0.id, $0.pixelSize) }, uniquingKeysWith: { a, _ in a })
    }

    @discardableResult
    static func writePNG(_ image: CGImage, to url: URL) -> Bool {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest)
    }

    /// How many Spaces show each of our pictures: one on a Space that isn't open must stay on disk.
    private func replaced(_ old: URL, with new: URL?) {
        var shown = AppDefaults.decode([String: Int].self, key: Self.shownKey) ?? [:]
        if isGenerated(old) { shown[old.lastPathComponent] = shown[old.lastPathComponent].flatMap { $0 > 1 ? $0 - 1 : nil } }
        if let new { shown[new.lastPathComponent, default: 0] += 1 }
        AppDefaults.encode(shown, key: Self.shownKey)
    }

    /// Keeps the newest picture of each screen and whatever a Space still shows. A Space that was closed never
    /// lets go of its picture, so only the 20 newest of those stay.
    private func deleteOldPictures() {
        var shown = AppDefaults.decode([String: Int].self, key: Self.shownKey) ?? [:]
        for name in shown.keys.sorted(by: { stamp(URL(fileURLWithPath: $0)) ?? "" > stamp(URL(fileURLWithPath: $1)) ?? "" }).dropFirst(20) { shown[name] = nil }
        AppDefaults.encode(shown, key: Self.shownKey)
        let keep = Set((Array(latest.values) + host.screens.compactMap { host.image(on: $0.id) }).map(\.lastPathComponent)).union(shown.keys)
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(atPath: directory.path) else { return }
        for name in files where name.hasPrefix("wallpaper-") && name.hasSuffix(".png") && !keep.contains(name) {
            try? fm.removeItem(at: directory.appendingPathComponent(name))
        }
        // Originals no picture stands for any more.
        let used = Set(keep.compactMap { originalID(URL(fileURLWithPath: $0)) } + active.values)
        AppDefaults.encode(loadOriginals().filter { !$0.key.hasPrefix("o") || used.contains($0.key) }, key: Self.originalsKey)
    }

    private func isGenerated(_ url: URL) -> Bool {
        url.lastPathComponent.hasPrefix("wallpaper-")
            && isSame(url.deletingLastPathComponent(), directory)
    }

    private func isSame(_ a: URL?, _ b: URL) -> Bool {
        a?.standardizedFileURL.path == b.standardizedFileURL.path
    }

    // MARK: Originals

    private func loadOriginals() -> [String: Original] {
        AppDefaults.decode([String: Original].self, key: Self.originalsKey) ?? [:]
    }

    /// The original stored under the screen itself, as releases before 1.3 did.
    private func oldOriginal(for screen: WallpaperScreen, in originals: [String: Original]) -> Original? {
        originals[screen.id] ?? originals[screen.legacyID]
    }

    /// Remembers what each open Space shows, for `active`. While running only screens that are new are looked at.
    private func saveOriginals(replacingOld: Bool) {
        var originals = loadOriginals()
        for screen in host.screens where replacingOld || active[screen.id] == nil {
            guard let url = host.image(on: screen.id) else { continue }
            if isGenerated(url) {
                if let id = originalID(url), originals[id] != nil {
                    active[screen.id] = id
                } else if let old = oldOriginal(for: screen, in: originals) {
                    originals[old.id] = old
                    active[screen.id] = old.id
                }
                continue
            }
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            let opts = host.options(on: screen.id)
            var color: Data?
            if let c = opts[.fillColor] as? NSColor {
                color = try? NSKeyedArchiver.archivedData(withRootObject: c, requiringSecureCoding: true)
            }
            let o = Original(url: url.absoluteString,
                             scaling: (opts[.imageScaling] as? NSNumber)?.intValue,
                             allowClipping: (opts[.allowClipping] as? NSNumber)?.boolValue,
                             fillColor: color)
            originals[o.id] = o
            active[screen.id] = o.id
        }
        AppDefaults.encode(originals, key: Self.originalsKey)
    }

    private func restoreOriginals(onlyOurs: Bool) {
        let originals = loadOriginals()
        guard !originals.isEmpty else { return }
        for screen in host.screens {
            let current = host.image(on: screen.id)
            let ours = current.map(isGenerated) ?? false
            let known = (ours ? current.flatMap(originalID) : active[screen.id]).flatMap { originals[$0] }
            // One of our pictures without a known original (an old release, an unplugged screen): better any than none.
            guard let o = known ?? oldOriginal(for: screen, in: originals) ?? (ours ? originals.values.first : nil),
                  let url = URL(string: o.url) else { continue }
            // Right after a change macOS may still report the original, so when turning off set it again anyway.
            guard ours || (!onlyOurs && (current == nil || isSame(current, url))) else { continue }
            var opts: [NSWorkspace.DesktopImageOptionKey: Any] = [:]
            if let s = o.scaling { opts[.imageScaling] = s }
            if let a = o.allowClipping { opts[.allowClipping] = a }
            if let d = o.fillColor,
               let c = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: d) {
                opts[.fillColor] = c
            }
            do {
                try host.setImage(url, options: opts, on: screen.id)
                if ours, let current { replaced(current, with: nil) }
            } catch {
                NSLog("Gökyüzü: orijinal duvar kâğıdı geri yüklenemedi: \(error.localizedDescription)")
            }
        }
    }
}
