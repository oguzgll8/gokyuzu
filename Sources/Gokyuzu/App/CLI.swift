// Gökyüzü — command line helpers (no UI): still renders and the app icon.

import AppKit
import CoreGraphics

enum CLI {
    static func usage() -> String {
        """
        Kullanım:
          Gokyuzu                                   menü çubuğu uygulaması
          Gokyuzu --render-png <yol> [--date <ISO8601>] [--width W --height H]
          Gokyuzu --render-sequence <klasör> --from <ISO8601> --to <ISO8601> --frames N [--width W --height H]
          Gokyuzu --render-icon <yol>               1024×1024 uygulama simgesi
        """
    }

    /// Returns an exit code, or nil when the arguments do not ask for a CLI action.
    static func run(_ args: [String]) -> Int32? {
        if args.contains("--help") || args.contains("-h") {
            print(usage())
            return 0
        }
        if let path = value(after: "--render-png", in: args) {
            return renderPNG(path: path, args: args)
        }
        if let dir = value(after: "--render-sequence", in: args) {
            return renderSequence(dir: dir, args: args)
        }
        if args.contains("--render-sequence") {
            fputs("--render-sequence için klasör yolu gerekli.\n\(usage())\n", stderr)
            return 2
        }
        if args.contains("--render-png") {
            fputs("--render-png için dosya yolu gerekli.\n\(usage())\n", stderr)
            return 2
        }
        if let path = value(after: "--render-icon", in: args) {
            return renderIcon(path: path)
        }
        if args.contains("--render-icon") {
            fputs("--render-icon için dosya yolu gerekli.\n", stderr)
            return 2
        }
        return nil
    }

    private static func value(after flag: String, in args: [String]) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count, !args[i + 1].hasPrefix("--") else { return nil }
        return args[i + 1]
    }

    // MARK: --render-png

    private static func renderPNG(path: String, args: [String], quiet: Bool = false) -> Int32 {
        let location = SettingsStore.storedLocation()
        var date = Date()
        if let s = value(after: "--date", in: args) {
            guard let d = parseDate(s, tz: location.timeZone) else {
                fputs("Tarih anlaşılamadı: \(s) (ör. 2026-06-21T20:15:00+03:00 ya da 2026-06-21T20:15)\n", stderr)
                return 2
            }
            date = d
        }
        let defaultSize = NSScreen.main.map { CGSize(width: $0.frame.width * $0.backingScaleFactor,
                                                     height: $0.frame.height * $0.backingScaleFactor) }
            ?? CGSize(width: 2880, height: 1800)
        let w = value(after: "--width", in: args).flatMap(Double.init) ?? defaultSize.width
        let h = value(after: "--height", in: args).flatMap(Double.init) ?? defaultSize.height
        guard w >= 16, h >= 16, w <= 16384, h <= 16384 else {
            fputs("Geçersiz boyut: \(w)×\(h)\n", stderr)
            return 2
        }
        var snapshot = Astronomy.snapshot(date: date, location: location)
        var settings = SettingsStore.storedRender()
        // Preview overrides: --theme natural|pastel|vivid|mono, --horizon none|hills|mountains|sea|city,
        // --clouds low,mid,high[,rain mm/h] (0…1 each), --snow, --fog, --depth 0…1, --decor
        if let t = value(after: "--theme", in: args).flatMap(SkyTheme.init(rawValue:)) { settings.theme = t }
        if let hz = value(after: "--horizon", in: args).flatMap(HorizonStyle.init(rawValue:)) { settings.horizon = hz }
        if let d = value(after: "--depth", in: args).flatMap(Double.init) { settings.dayDepth = d }   // 0…1
        if args.contains("--decor") { settings.decorClouds = true }
        if let c = value(after: "--clouds", in: args) {
            let v = c.split(separator: ",").compactMap { Double($0) }
            let low = v.count > 0 ? v[0] : 0, mid = v.count > 1 ? v[1] : 0, high = v.count > 2 ? v[2] : 0
            snapshot.weather = WeatherInfo(cloudCover: min(1, max(low, mid, high)), lowCloud: low, midCloud: mid,
                                           highCloud: high, precipitation: v.count > 3 ? v[3] : 0,
                                           isSnow: args.contains("--snow"), fog: args.contains("--fog"), fetchedAt: Date())
            settings.showWeather = true
        }
        guard let image = SkyImageRenderer.render(size: CGSize(width: w.rounded(), height: h.rounded()),
                                                  snapshot: snapshot, settings: settings,
                                                  pxScale: h > 1300 ? 2 : 1) else {
            fputs("Görüntü oluşturulamadı.\n", stderr)
            return 1
        }
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        // Never over an existing file: another program could start the app with these arguments.
        guard !FileManager.default.fileExists(atPath: url.path) else {
            fputs("Bu ad kullanılıyor: \(url.path)\n", stderr)
            return 1
        }
        guard WallpaperSync.writePNG(image, to: url) else {
            fputs("PNG yazılamadı: \(url.path)\n", stderr)
            return 1
        }
        if !quiet { print("\(url.path) · \(Int(w))×\(Int(h)) · \(location.name) · \(ISO8601DateFormatter().string(from: date))") }
        return 0
    }

    // MARK: --render-sequence (time-lapse frames for videos)

    /// `--render-sequence <dir> --from <ISO> --to <ISO> --frames N [--width W --height H]` plus the
    /// same preview overrides as --render-png (theme, horizon, clouds…). Writes <dir>/f00000.png …
    private static func renderSequence(dir: String, args: [String]) -> Int32 {
        let tz = SettingsStore.storedLocation().timeZone
        guard let fromS = value(after: "--from", in: args), let toS = value(after: "--to", in: args),
              let from = parseDate(fromS, tz: tz), let to = parseDate(toS, tz: tz),
              let n = value(after: "--frames", in: args).flatMap(Int.init), n >= 1 else {
            fputs("--render-sequence için --from, --to ve --frames gerekli.\n", stderr)
            return 2
        }
        let out = (dir as NSString).expandingTildeInPath
        try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
        for i in 0..<n {
            let t = n == 1 ? 0 : Double(i) / Double(n - 1)
            let date = from.addingTimeInterval(t * to.timeIntervalSince(from))
            var frameArgs = args.filter { $0 != "--render-sequence" }
            if let k = frameArgs.firstIndex(of: "--date") { frameArgs.removeSubrange(k...min(k + 1, frameArgs.count - 1)) }
            frameArgs += ["--date", ISO8601DateFormatter().string(from: date)]
            let path = (out as NSString).appendingPathComponent(String(format: "f%05d.png", i))
            let code = autoreleasepool { renderPNG(path: path, args: frameArgs, quiet: true) }
            if code != 0 { return code }
        }
        print("\(n) kare → \(out)")
        return 0
    }

    static func parseDate(_ s: String, tz: TimeZone) -> Date? {
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: s) { return d }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: s) { return d }
        // No zone given → local time at the stored location.
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = tz
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
            f.dateFormat = format
            if let d = f.date(from: s) { return d }
        }
        return nil
    }

    // MARK: --render-icon

    private static func renderIcon(path: String) -> Int32 {
        guard let image = AppIcon.make(size: 1024) else {
            fputs("Simge oluşturulamadı.\n", stderr)
            return 1
        }
        let url = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        // Never over an existing file: another program could start the app with these arguments.
        guard !FileManager.default.fileExists(atPath: url.path) else {
            fputs("Bu ad kullanılıyor: \(url.path)\n", stderr)
            return 1
        }
        guard WallpaperSync.writePNG(image, to: url) else {
            fputs("PNG yazılamadı: \(url.path)\n", stderr)
            return 1
        }
        print(url.path)
        return 0
    }
}

/// Procedural golden-hour icon in the macOS icon grid (824 pt rounded square on a 1024 canvas).
enum AppIcon {
    static func make(size: Int) -> CGImage? {
        let s = CGFloat(size)
        let cs = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let k = s / 1024
        let tile = CGRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
        let radius = 185 * k
        let shape = CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil)

        func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
            CGColor(colorSpace: cs, components: [r, g, b, a])!
        }

        // Drop shadow (macOS icon style).
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 28 * k, color: color(0, 0, 0, 0.35))
        ctx.addPath(shape)
        ctx.setFillColor(color(0.2, 0.15, 0.3))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(shape)
        ctx.clip()

        let horizonY = tile.minY + tile.height * 0.34
        // Sky: deep indigo → violet → rose → orange → gold at the horizon.
        let sky = CGGradient(colorsSpace: cs, colors: [
            color(0.99, 0.80, 0.42), color(0.98, 0.56, 0.33), color(0.89, 0.38, 0.42),
            color(0.52, 0.27, 0.52), color(0.20, 0.17, 0.42), color(0.10, 0.10, 0.28),
        ] as CFArray, locations: [0.0, 0.14, 0.32, 0.55, 0.80, 1.0])!
        ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: horizonY), end: CGPoint(x: 0, y: tile.maxY), options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])

        // A few early stars.
        let stars: [(CGFloat, CGFloat, CGFloat)] = [(0.18, 0.88, 5), (0.32, 0.79, 3.5), (0.74, 0.90, 4.5),
                                                    (0.86, 0.77, 3), (0.55, 0.93, 3), (0.64, 0.80, 2.5)]
        for (fx, fy, r) in stars {
            let c = CGPoint(x: tile.minX + tile.width * fx, y: tile.minY + tile.height * fy)
            ctx.setFillColor(color(1, 0.97, 0.92, 0.85))
            ctx.fillEllipse(in: CGRect(x: c.x - r * k, y: c.y - r * k, width: 2 * r * k, height: 2 * r * k))
        }

        // Sun glow + disc, sitting on the horizon.
        let sun = CGPoint(x: tile.midX, y: horizonY + 46 * k)
        let glow = CGGradient(colorsSpace: cs, colors: [color(1, 0.93, 0.70, 0.95), color(1, 0.72, 0.40, 0.45), color(1, 0.55, 0.35, 0)] as CFArray,
                              locations: [0, 0.35, 1])!
        ctx.drawRadialGradient(glow, startCenter: sun, startRadius: 0, endCenter: sun, endRadius: 360 * k, options: [])
        let disc = CGGradient(colorsSpace: cs, colors: [color(1, 0.99, 0.90), color(1, 0.86, 0.52)] as CFArray, locations: [0, 1])!
        ctx.saveGState()
        ctx.addEllipse(in: CGRect(x: sun.x - 118 * k, y: sun.y - 118 * k, width: 236 * k, height: 236 * k))
        ctx.clip()
        ctx.drawLinearGradient(disc, start: CGPoint(x: 0, y: sun.y + 118 * k), end: CGPoint(x: 0, y: sun.y - 118 * k), options: [])
        ctx.restoreGState()

        // Sea.
        let sea = CGGradient(colorsSpace: cs, colors: [color(0.36, 0.25, 0.45), color(0.14, 0.13, 0.32), color(0.07, 0.08, 0.22)] as CFArray,
                             locations: [0, 0.45, 1])!
        ctx.saveGState()
        ctx.clip(to: CGRect(x: tile.minX, y: tile.minY, width: tile.width, height: horizonY - tile.minY))
        ctx.drawLinearGradient(sea, start: CGPoint(x: 0, y: horizonY), end: CGPoint(x: 0, y: tile.minY), options: [])
        // Sun reflection: broken golden streaks.
        var y = horizonY - 14 * k
        var i: CGFloat = 0
        while y > tile.minY + 30 * k {
            let t = (horizonY - y) / (horizonY - tile.minY)
            let halfW = (150 - 95 * t) * k * (i.truncatingRemainder(dividingBy: 2) == 0 ? 1 : 0.7)
            ctx.setFillColor(color(1, 0.80, 0.50, 0.75 * (1 - t)))
            let h = (10 - 4 * t) * k
            ctx.addPath(CGPath(roundedRect: CGRect(x: sun.x - halfW, y: y - h, width: halfW * 2, height: h),
                               cornerWidth: h / 2, cornerHeight: h / 2, transform: nil))
            ctx.fillPath()
            y -= (24 + 18 * t) * k
            i += 1
        }
        ctx.restoreGState()

        // Horizon highlight.
        ctx.setFillColor(color(1, 0.88, 0.65, 0.65))
        ctx.fill(CGRect(x: tile.minX, y: horizonY - 1.5 * k, width: tile.width, height: 3 * k))

        // Glass sheen and inner edge.
        let sheen = CGGradient(colorsSpace: cs, colors: [color(1, 1, 1, 0.16), color(1, 1, 1, 0)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(sheen, start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.midY), options: [])
        ctx.restoreGState()

        ctx.addPath(shape)
        ctx.setStrokeColor(color(1, 1, 1, 0.18))
        ctx.setLineWidth(2 * k)
        ctx.strokePath()

        return ctx.makeImage()
    }
}
