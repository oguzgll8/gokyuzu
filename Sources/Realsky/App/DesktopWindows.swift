// Realsky — one borderless sky window per screen, behind the desktop icons.

import AppKit

final class DesktopSkyWindow: NSWindow {
    let skyView: SkyRenderView
    var displayID: CGDirectDisplayID
    fileprivate var isPaused = false
    fileprivate var missedPush = false      // a snapshot arrived while paused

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

    /// Survives restarts and reconnects, and tells two screens of the same model apart.
    var stableID: String {
        guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue() else { return String(displayID) }
        return CFUUIDCreateString(nil, uuid) as String
    }
}

/// `SettingsStore.disabledScreens` holds stable IDs; releases before 1.3 stored localized names, which still count.
enum ScreenChoice {
    static func isOn(_ id: String, name: String, disabled: Set<String>) -> Bool {
        !disabled.contains(id) && !disabled.contains(name)
    }

    /// The new `disabledScreens` after switching one screen. `all`: every connected screen.
    static func setting(_ on: Bool, _ id: String, name: String, in disabled: Set<String>,
                        all: [(id: String, name: String)]) -> Set<String> {
        var out = disabled
        // An old name entry covers every screen of that model: spell it out before changing one of them.
        if out.remove(name) != nil { out.formUnion(all.filter { $0.name == name }.map(\.id)) }
        if on { out.remove(id) } else { out.insert(id) }
        return out
    }
}

final class DesktopWindowManager {
    private(set) var windows: [DesktopSkyWindow] = []
    var panorama = true { didSet { if panorama != oldValue { layoutCanvas() } } }
    /// Screens the user switched off (see ScreenChoice).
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
        // Without Metal there is nothing to draw: leave the wallpaper visible.
        let screens = SkyRendererCore.shared == nil ? [] : NSScreen.screens.filter { ScreenChoice.isOn($0.stableID, name: $0.localizedName, disabled: disabledScreens) }
        var keep: [DesktopSkyWindow] = []
        for screen in screens {
            let id = screen.displayID
            if let existing = windows.first(where: { w in w.displayID == id && !keep.contains { $0 === w } }) {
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
        for w in windows {
            w.missedPush = w.isPaused
            if !w.isPaused { w.skyView.update(snapshot: snapshot, settings: settings) }
        }
    }

    func updatePause() {
        for w in windows {
            w.isPaused = globallyPaused || !w.occlusionState.contains(.visible)
            w.skyView.setPaused(w.isPaused)
            if !w.isPaused, w.missedPush, let snap = lastSnapshot {
                w.missedPush = false
                w.skyView.update(snapshot: snap, settings: lastSettings)
            }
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
