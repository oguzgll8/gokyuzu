// Gökyüzü — "Kareyi kaydet": writes the current sky as a PNG.

import AppKit
import ImageIO
import UniformTypeIdentifiers

enum FrameExporter {
    private static var isBusy = false

    /// Asks where to save, then renders and writes off the main thread. The save panel itself confirms replacing a file.
    static func save(snapshot: SkySnapshot, settings: RenderSettings, screen: NSScreen?,
                     canvasRect: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)) {
        guard !isBusy, let screen = screen ?? NSScreen.main else { return }
        isBusy = true
        let size = CGSize(width: screen.frame.width * screen.backingScaleFactor,
                          height: screen.frame.height * screen.backingScaleFactor)
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.canCreateDirectories = true
        panel.directoryURL = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
        panel.nameFieldStringValue = defaultName(snapshot)
        NSApp.activate()
        panel.begin { response in
            guard response == .OK, let url = panel.url else { isBusy = false; return }
            DispatchQueue.global(qos: .userInitiated).async {
                let error = write(snapshot: snapshot, settings: settings, size: size, pxScale: screen.backingScaleFactor, canvasRect: canvasRect, to: url)
                DispatchQueue.main.async {
                    isBusy = false
                    if let error { show(error) }
                }
            }
        }
    }

    /// "Gökyüzü İstanbul 2026-12-27 18.30.png", in the place's own time.
    static func defaultName(_ snapshot: SkySnapshot) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = snapshot.location.timeZone
        f.dateFormat = "yyyy-MM-dd HH.mm"
        let place = snapshot.location.name.components(separatedBy: CharacterSet(charactersIn: "/:")).joined(separator: "-")
        return "Gökyüzü \(place) \(f.string(from: snapshot.date)).png"
    }

    /// Returns what went wrong, or nil. The file appears only when complete.
    static func write(snapshot: SkySnapshot, settings: RenderSettings, size: CGSize, pxScale: Double, canvasRect: CGRect, to url: URL) -> String? {
        let data = NSMutableData()
        guard let image = SkyImageRenderer.render(size: size, snapshot: snapshot, settings: settings, canvasRect: canvasRect, pxScale: pxScale),
              let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return L("Görüntü oluşturulamadı.", "The picture could not be created.")
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            return L("Görüntü oluşturulamadı.", "The picture could not be created.")
        }
        do {
            try data.write(to: url, options: .atomic)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private static func show(_ error: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = L("Kare kaydedilemedi", "The frame could not be saved")
        alert.informativeText = error
        NSApp.activate()
        alert.runModal()
    }
}
