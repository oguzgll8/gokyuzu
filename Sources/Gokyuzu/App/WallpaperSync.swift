// Gökyüzü — optional real wallpaper / lock screen sync.
// Saves the user's original wallpaper before the first change and restores it when turned off or on quit.

import AppKit
import ImageIO
import UniformTypeIdentifiers

final class WallpaperSync {
    static let interval: TimeInterval = 10 * 60
    private static let originalsKey = "wallpaperOriginals"

    /// Snapshot + settings provider (current real time, not the scrubbed one).
    var makeSnapshot: () -> (SkySnapshot, RenderSettings)?

    private var timer: Timer?
    private(set) var isActive = false

    private struct Original: Codable {
        var url: String
        var scaling: Int?
        var allowClipping: Bool?
        var fillColor: Data?
    }

    init(makeSnapshot: @escaping () -> (SkySnapshot, RenderSettings)?) {
        self.makeSnapshot = makeSnapshot
    }

    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Gokyuzu", isDirectory: true)
    }

    // MARK: On / off

    func start() {
        guard !isActive else { return }
        isActive = true
        saveOriginalsIfNeeded()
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
        restoreOriginals()
    }

    /// Called at launch when sync is off: undo a previous run that ended without restoring (crash / force quit).
    func restoreLeftovers() {
        if AppDefaults.store.data(forKey: Self.originalsKey) != nil { restoreOriginals() }
    }

    /// Screens changed → render right away so a new display gets the sky too.
    func screensChanged() {
        guard isActive else { return }
        saveOriginalsIfNeeded()
        update()
    }

    // MARK: Rendering

    func update() {
        guard isActive, let (snapshot, settings) = makeSnapshot() else { return }
        let dir = Self.directory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let stamp = Int(Date().timeIntervalSince1970)
        var current: Set<String> = []
        for screen in NSScreen.screens {
            let scale = screen.backingScaleFactor
            let size = CGSize(width: (screen.frame.width * scale).rounded(), height: (screen.frame.height * scale).rounded())
            guard let image = SkyImageRenderer.render(size: size, snapshot: snapshot, settings: settings) else { continue }
            let url = dir.appendingPathComponent("wallpaper-\(screen.displayID)-\(stamp).png")
            guard Self.writePNG(image, to: url) else { continue }
            do {
                try NSWorkspace.shared.setDesktopImageURL(url, for: screen,
                                                          options: [.imageScaling: NSImageScaling.scaleProportionallyUpOrDown.rawValue,
                                                                    .allowClipping: true])
                current.insert(url.lastPathComponent)
            } catch {
                NSLog("Gökyüzü: duvar kâğıdı ayarlanamadı: \(error.localizedDescription)")
            }
        }
        deleteGenerated(except: current)
    }

    @discardableResult
    static func writePNG(_ image: CGImage, to url: URL) -> Bool {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else { return false }
        CGImageDestinationAddImage(dest, image, nil)
        return CGImageDestinationFinalize(dest)
    }

    private func deleteGenerated(except keep: Set<String>) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(atPath: Self.directory.path) else { return }
        for name in files where name.hasPrefix("wallpaper-") && name.hasSuffix(".png") && !keep.contains(name) {
            try? fm.removeItem(at: Self.directory.appendingPathComponent(name))
        }
    }

    private func isGenerated(_ url: URL) -> Bool {
        url.standardizedFileURL.path.hasPrefix(Self.directory.standardizedFileURL.path)
    }

    // MARK: Originals

    private func loadOriginals() -> [String: Original] {
        AppDefaults.decode([String: Original].self, key: Self.originalsKey) ?? [:]
    }

    private func saveOriginalsIfNeeded() {
        var originals = loadOriginals()
        var changed = false
        for screen in NSScreen.screens {
            let key = String(screen.displayID)
            guard originals[key] == nil,
                  let url = NSWorkspace.shared.desktopImageURL(for: screen),
                  !isGenerated(url) else { continue }
            let opts = NSWorkspace.shared.desktopImageOptions(for: screen) ?? [:]
            var color: Data?
            if let c = opts[.fillColor] as? NSColor {
                color = try? NSKeyedArchiver.archivedData(withRootObject: c, requiringSecureCoding: true)
            }
            originals[key] = Original(url: url.absoluteString,
                                      scaling: (opts[.imageScaling] as? NSNumber)?.intValue,
                                      allowClipping: (opts[.allowClipping] as? NSNumber)?.boolValue,
                                      fillColor: color)
            changed = true
        }
        if changed { AppDefaults.encode(originals, key: Self.originalsKey) }
    }

    private func restoreOriginals() {
        let originals = loadOriginals()
        guard !originals.isEmpty else { deleteGenerated(except: []); return }
        let fallback = originals.values.first
        var allRestored = true
        for screen in NSScreen.screens {
            // Screens we never saved only get the fallback if they currently show one of our images.
            let showsOurs = NSWorkspace.shared.desktopImageURL(for: screen).map(isGenerated) ?? false
            guard let o = originals[String(screen.displayID)] ?? (showsOurs ? fallback : nil),
                  let url = URL(string: o.url) else { continue }
            var opts: [NSWorkspace.DesktopImageOptionKey: Any] = [:]
            if let s = o.scaling { opts[.imageScaling] = s }
            if let a = o.allowClipping { opts[.allowClipping] = a }
            if let d = o.fillColor,
               let c = try? NSKeyedUnarchiver.unarchivedObject(ofClass: NSColor.self, from: d) {
                opts[.fillColor] = c
            }
            do {
                try NSWorkspace.shared.setDesktopImageURL(url, for: screen, options: opts)
            } catch {
                allRestored = false
                NSLog("Gökyüzü: orijinal duvar kâğıdı geri yüklenemedi: \(error.localizedDescription)")
            }
        }
        if allRestored {
            AppDefaults.store.removeObject(forKey: Self.originalsKey)
            deleteGenerated(except: [])
        }
    }
}
