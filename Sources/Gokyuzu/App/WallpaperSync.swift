// Gökyüzü — optional real wallpaper / lock screen sync.
// Saves the user's original wallpaper before the first change and restores it when turned off or on quit.
// A picture that is neither ours nor the saved original is the user's own choice and is never replaced.

import AppKit
import ImageIO
import UniformTypeIdentifiers

struct WallpaperScreen {
    var id: String              // NSScreen.stableID
    var legacyID: String        // display number, the key used before 1.3
    var pixelSize: CGSize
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
                                              height: (s.frame.height * s.backingScaleFactor).rounded()))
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

    /// Snapshot + settings provider (current real time, not the scrubbed one).
    var makeSnapshot: () -> (SkySnapshot, RenderSettings)?

    private let host: WallpaperHost
    private let directory: URL
    private let renderQueue = DispatchQueue(label: "com.gokyuzu.wallpaper", qos: .utility)
    private var renderID = 0
    private var timer: Timer?
    private var latest: [String: URL] = [:]             // screen → newest picture
    private var knownScreens: [String: CGSize] = [:]
    private(set) var isActive = false

    private struct Original: Codable {
        var url: String
        var scaling: Int?
        var allowClipping: Bool?
        var fillColor: Data?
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
            if let url = latest[screen.id], !isSame(host.image(on: screen.id), url) { show(url, on: screen) }
        }
    }

    // MARK: Rendering

    /// Renders and writes off the main thread (about a quarter of a second per screen), then sets the pictures.
    func update() {
        guard isActive, let (snapshot, settings) = makeSnapshot() else { return }
        let screens = host.screens
        knownScreens = sizes(screens)
        renderID += 1
        let id = renderID, dir = directory
        let stamp = Int(Date().timeIntervalSince1970 * 1000)    // macOS caches by path: always a new name
        renderQueue.async { [weak self] in
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var made: [(WallpaperScreen, URL)] = []
            for screen in screens {
                autoreleasepool {
                    let url = dir.appendingPathComponent("wallpaper-\(screen.id)-\(stamp).png")
                    if let image = SkyImageRenderer.render(size: screen.pixelSize, snapshot: snapshot, settings: settings),
                       Self.writePNG(image, to: url) { made.append((screen, url)) }
                }
            }
            DispatchQueue.main.async {
                guard let self, self.isActive, id == self.renderID else {
                    made.forEach { try? FileManager.default.removeItem(at: $0.1) }
                    return
                }
                for (screen, url) in made {
                    self.show(url, on: screen)
                    self.latest[screen.id] = url
                }
                self.deleteOldPictures()
            }
        }
    }

    private func show(_ url: URL, on screen: WallpaperScreen) {
        guard mayReplace(screen) else { return }
        do {
            try host.setImage(url, options: [.imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                                             .allowClipping: true], on: screen.id)
        } catch {
            NSLog("Gökyüzü: duvar kâğıdı ayarlanamadı: \(error.localizedDescription)")
        }
    }

    /// Only over our own picture or over an original we can put back.
    private func mayReplace(_ screen: WallpaperScreen) -> Bool {
        guard let current = host.image(on: screen.id) else { return false }
        if isGenerated(current) { return true }
        return original(for: screen, in: loadOriginals()).flatMap { URL(string: $0.url) }.map { isSame(current, $0) } ?? false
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

    /// Keeps the newest picture of each screen and whatever a screen still shows.
    private func deleteOldPictures() {
        let keep = Set((Array(latest.values) + host.screens.compactMap { host.image(on: $0.id) }).map(\.lastPathComponent))
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(atPath: directory.path) else { return }
        for name in files where name.hasPrefix("wallpaper-") && name.hasSuffix(".png") && !keep.contains(name) {
            try? fm.removeItem(at: directory.appendingPathComponent(name))
        }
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

    private func original(for screen: WallpaperScreen, in originals: [String: Original]) -> Original? {
        originals[screen.id] ?? originals[screen.legacyID]
    }

    private func saveOriginals(replacingOld: Bool) {
        var originals = loadOriginals()
        for screen in host.screens {
            guard replacingOld || original(for: screen, in: originals) == nil,
                  let url = host.image(on: screen.id), !isGenerated(url),
                  FileManager.default.fileExists(atPath: url.path) else { continue }
            let opts = host.options(on: screen.id)
            var color: Data?
            if let c = opts[.fillColor] as? NSColor {
                color = try? NSKeyedArchiver.archivedData(withRootObject: c, requiringSecureCoding: true)
            }
            originals[screen.legacyID] = nil
            originals[screen.id] = Original(url: url.absoluteString,
                                            scaling: (opts[.imageScaling] as? NSNumber)?.intValue,
                                            allowClipping: (opts[.allowClipping] as? NSNumber)?.boolValue,
                                            fillColor: color)
        }
        AppDefaults.encode(originals, key: Self.originalsKey)
    }

    private func restoreOriginals(onlyOurs: Bool) {
        let originals = loadOriginals()
        guard !originals.isEmpty else { return }
        for screen in host.screens {
            let current = host.image(on: screen.id)
            let ours = current.map(isGenerated) ?? false
            // A screen we have no entry for only gets another screen's original if it shows one of our pictures.
            guard let o = original(for: screen, in: originals) ?? (ours ? originals.values.first : nil),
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
            } catch {
                NSLog("Gökyüzü: orijinal duvar kâğıdı geri yüklenemedi: \(error.localizedDescription)")
            }
        }
    }
}
