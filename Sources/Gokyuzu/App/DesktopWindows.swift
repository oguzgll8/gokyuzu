// Gökyüzü — one borderless sky window per screen, behind the desktop icons.

import AppKit

final class DesktopSkyWindow: NSWindow {
    let skyView: SkyRenderView
    var displayID: CGDirectDisplayID

    init(screen: NSScreen, displayID: CGDirectDisplayID) {
        self.displayID = displayID
        skyView = SkyRenderView(frame: NSRect(origin: .zero, size: screen.frame.size))
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
        hasShadow = false
        isOpaque = true
        backgroundColor = .black
        isReleasedWhenClosed = false
        animationBehavior = .none
        skyView.autoresizingMask = [.width, .height]
        contentView = skyView
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}

final class DesktopWindowManager {
    private(set) var windows: [DesktopSkyWindow] = []
    var panorama = true { didSet { if panorama != oldValue { layoutCanvas() } } }
    /// Screens (by localized name) the user switched off.
    var disabledScreens: Set<String> = [] { didSet { if disabledScreens != oldValue { rebuild() } } }

    /// External reasons to pause every view (screens asleep, session locked).
    var globallyPaused = false { didSet { if globallyPaused != oldValue { updatePause() } } }

    private var lastSnapshot: SkySnapshot?
    private var lastSettings = RenderSettings()
    private var occlusionObservers: [NSObjectProtocol] = []

    /// True when no window is visible (or everything is paused) — the clock can idle.
    var allPaused: Bool {
        globallyPaused || windows.allSatisfy { !$0.occlusionState.contains(.visible) }
    }

    var onVisibilityChange: (() -> Void)?

    func rebuild() {
        let screens = NSScreen.screens.filter { !disabledScreens.contains($0.localizedName) }
        var keep: [DesktopSkyWindow] = []
        for screen in screens {
            let id = screen.displayID
            if let existing = windows.first(where: { $0.displayID == id }) {
                existing.setFrame(screen.frame, display: true)
                keep.append(existing)
            } else {
                let w = DesktopSkyWindow(screen: screen, displayID: id)
                keep.append(w)
            }
        }
        for old in windows where !keep.contains(where: { $0 === old }) {
            old.orderOut(nil)
            old.close()
        }
        windows = keep
        for w in windows { w.orderFront(nil) }
        observeOcclusion()
        layoutCanvas()
        if let snap = lastSnapshot { push(snapshot: snap, settings: lastSettings) }
        updatePause()
    }

    func push(snapshot: SkySnapshot, settings: RenderSettings) {
        lastSnapshot = snapshot
        lastSettings = settings
        for w in windows { w.skyView.update(snapshot: snapshot, settings: settings) }
    }

    func updatePause() {
        for w in windows {
            w.skyView.setPaused(globallyPaused || !w.occlusionState.contains(.visible))
        }
    }

    func closeAll() {
        for w in windows { w.orderOut(nil); w.close() }
        windows = []
    }

    private func layoutCanvas() {
        let frames = windows.map(\.frame)
        guard let first = frames.first else { return }
        let union = frames.dropFirst().reduce(first) { $0.union($1) }
        for w in windows {
            if panorama && windows.count > 1 && union.width > 0 && union.height > 0 {
                let f = w.frame
                w.skyView.canvasRect = CGRect(x: (f.minX - union.minX) / union.width,
                                              y: (f.minY - union.minY) / union.height,
                                              width: f.width / union.width,
                                              height: f.height / union.height)
            } else {
                w.skyView.canvasRect = CGRect(x: 0, y: 0, width: 1, height: 1)
            }
        }
    }

    private func observeOcclusion() {
        occlusionObservers.forEach(NotificationCenter.default.removeObserver)
        occlusionObservers = windows.map { w in
            NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification,
                                                   object: w, queue: .main) { [weak self] _ in
                self?.updatePause()
                self?.onVisibilityChange?()
            }
        }
    }
}
