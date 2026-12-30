// Realsky — application controller: wires settings, clock, windows, menu bar, audio, wallpaper sync.

import AppKit
import SwiftUI
import Combine

final class AppController: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    /// Posted by a second launch (Finder, Launchpad, Spotlight) so the running copy opens its panel.
    static let showPanelNotification = Notification.Name("com.gokyuzu.app.showPanel")

    let settings = SettingsStore()
    let power = PowerMonitor()
    let locator = LocationService()
    let loginItem = LoginItem()
    let windows = DesktopWindowManager()
    let sound = AmbientSound()
    let weather = WeatherService()
    lazy var clock = SkyClock(location: settings.location)
    lazy var wallpaper = WallpaperSync { [weak self] in
        guard let self else { return nil }
        let snap = self.withWeather(Astronomy.snapshot(date: Date(), location: self.settings.location))
        return (snap, self.effectiveSettings(for: snap))
    }

    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var bag: Set<AnyCancellable> = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var appearanceObservation: NSKeyValueObservation?
    private var screensAsleep = false
    private var sessionInactive = false
    private var screenLocked = false
    private var lastSymbol = ""
    private var pendingSettingsPush = false

    /// Settings as the renderer should see them (battery saver, Dark Mode and meteor showers applied).
    private func effectiveSettings(for snapshot: SkySnapshot) -> RenderSettings {
        var s = settings.render
        if settings.batterySaver && power.shouldSavePower { s.lowPower = true }
        // "Karanlık moda uy": while macOS is in Dark Mode the daytime sky is at least this deep.
        if s.followDarkMode && isDarkMode { s.dayDepth = max(s.dayDepth, 0.7) }
        s.meteorRate = (SkyEvents.meteorRate(at: snapshot.date, location: snapshot.location) * 10).rounded() / 10
        return s
    }

    private func withWeather(_ snapshot: SkySnapshot) -> SkySnapshot {
        var s = snapshot
        s.weather = settings.render.showWeather ? weather.usable : nil
        return s
    }

    private var isDarkMode: Bool {
        NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        windows.panorama = settings.panorama
        windows.disabledScreens = settings.disabledScreens
        windows.onVisibilityChange = { [weak self] in
            guard let self, !self.windows.allPaused else { return }
            self.clock.refresh()
        }
        windows.rebuild()

        clock.isIdle = { [weak self] in
            guard let self else { return true }
            return self.windows.allPaused && !self.popover.isShown
        }
        clock.onIdleTick = { [weak self] date in self?.idleTick(date) }
        clock.onSnapshot = { [weak self] snap in self?.apply(snapshot: snap) }

        setupStatusItem()
        setupPopover()
        observeSettings()
        observeSystem()

        locator.onAutoLocation = { [weak self] loc in
            guard let self, self.settings.autoLocation, !Self.isSamePlace(loc, self.settings.location) else { return }
            self.settings.location = loc
        }
        locator.lastNamed = settings.location
        if settings.autoLocation { locator.setAutomatic(true) }

        sound.setVolume(settings.soundVolume)
        sound.setEnabled(settings.soundEnabled)

        if settings.wallpaperSync { wallpaper.start() } else { wallpaper.restoreLeftovers() }

        weather.onChange = { [weak self] in self?.schedulePush() }
        if settings.render.showWeather { weather.start(location: settings.location) }

        clock.start()
    }

    /// Clicking the app again in Finder / Launchpad / Dock opens the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPopover()
        return false
    }

    func showPopover() {
        guard !popover.isShown else { return }
        togglePopover(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        if wallpaper.isActive { wallpaper.stop() }
        windows.closeAll()
    }

    // MARK: Snapshot fan-out

    private func apply(snapshot raw: SkySnapshot) {
        let snapshot = withWeather(raw)
        windows.push(snapshot: snapshot, settings: effectiveSettings(for: snapshot))
        sound.update(sunAltitudeDeg: snapshot.sun.altitude * 180 / .pi, horizon: settings.render.horizon,
                     weather: snapshot.weather)
        updateStatusIcon(snapshot)
    }

    private var lastIdleIcon = Date.distantPast

    /// Nothing is visible: only keep the sound and the menu bar icon in step, and notice a missed wake or unlock.
    private func idleTick(_ date: Date) {
        if windows.globallyPaused {
            readPauseState()
        } else if abs(date.timeIntervalSince(lastIdleIcon)) > 60 {
            lastIdleIcon = date
            updateStatusIcon(Astronomy.snapshot(date: date, location: settings.location))
        }
        if sound.enabled && !sound.suspended {
            sound.update(sunAltitudeDeg: Astronomy.sunAltitudeDeg(date: date, location: settings.location),
                         horizon: settings.render.horizon,
                         weather: settings.render.showWeather ? weather.usable : nil)
        }
    }

    /// Automatic location jitters by a few metres each time; that must not count as a move.
    private static func isSamePlace(_ a: GeoLocation, _ b: GeoLocation) -> Bool {
        a.name == b.name && a.timeZoneID == b.timeZoneID
            && abs(a.latitudeDeg - b.latitudeDeg) < 0.01 && abs(a.longitudeDeg - b.longitudeDeg) < 0.01
    }

    // MARK: Menu bar

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageOnly
            button.image = Self.statusImage("sun.max.fill")
        }
    }

    private static func statusImage(_ name: String) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium)
        let img = NSImage(systemSymbolName: name, accessibilityDescription: "Realsky")?.withSymbolConfiguration(config)
        img?.isTemplate = true
        return img
    }

    private func updateStatusIcon(_ snap: SkySnapshot) {
        // At night the icon shows the real Moon phase.
        let symbol = snap.phase == .night
            ? SkyText.moonPhaseSymbol(snap.moon.phase)
            : SkyText.phaseSymbol(snap.phase, isMorning: snap.isMorning)
        let alt = snap.sun.altitude * 180 / .pi
        let tip = "Realsky — " + SkyText.phaseName(snap.phase, isMorning: snap.isMorning, sunAltitudeDeg: alt)
        guard let button = statusItem?.button else { return }
        if symbol != lastSymbol {
            lastSymbol = symbol
            button.image = Self.statusImage(symbol)
        }
        if button.toolTip != tip { button.toolTip = tip }
    }

    private func setupPopover() {
        let panel = MenuPanel(settings: settings, clock: clock, locator: locator, power: power, loginItem: loginItem,
                              weather: weather, saveFrame: { [weak self] in self?.saveFrame() })
        let host = NSHostingController(rootView: panel)
        host.sizingOptions = [.preferredContentSize]
        // Without this the hosted view gets a top safe-area inset in the popover and the header is clipped.
        host.safeAreaRegions = []
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
    }

    /// "Kareyi kaydet": the sky as it is shown now on the screen with the pointer, as a PNG.
    private func saveFrame() {
        guard let snap = clock.snapshot else { return }
        let snapshot = withWeather(snap)
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }
        let window = windows.windows.first { $0.displayID == screen?.displayID }
        FrameExporter.save(snapshot: snapshot, settings: effectiveSettings(for: snapshot), screen: screen,
                           canvasRect: window?.skyView.canvasRect ?? CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    @objc private func togglePopover(_ sender: Any?) {
        if popover.isShown {
            popover.performClose(sender)
            return
        }
        guard let button = statusItem.button else { return }
        loginItem.refresh()
        clock.refresh()
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func popoverDidClose(_ notification: Notification) {
        // Leaving the panel ends a demo but keeps a deliberate preview until "Şimdi" (or the next sleep).
        // A drag cut off by the closing panel never reports its end and would keep the clock at 20 Hz.
        if clock.isScrubbing { clock.endScrub() }
        if clock.isDemo { clock.stopDemo(returnToNow: true) }
    }

    // MARK: Settings

    private func observeSettings() {
        settings.$render.dropFirst().removeDuplicates().sink { [weak self] _ in self?.schedulePush() }.store(in: &bag)
        power.$onBattery.dropFirst().sink { [weak self] _ in self?.schedulePush() }.store(in: &bag)
        power.$lowPowerMode.dropFirst().sink { [weak self] _ in self?.schedulePush() }.store(in: &bag)
        settings.$batterySaver.dropFirst().sink { [weak self] _ in self?.schedulePush() }.store(in: &bag)

        settings.$location.dropFirst().removeDuplicates().sink { [weak self] loc in
            self?.clock.location = loc
            self?.weather.locationChanged(loc)
        }.store(in: &bag)

        settings.$render.map(\.showWeather).dropFirst().removeDuplicates().sink { [weak self] on in
            guard let self else { return }
            DispatchQueue.main.async { on ? self.weather.start(location: self.settings.location) : self.weather.stop() }
        }.store(in: &bag)

        settings.$disabledScreens.dropFirst().removeDuplicates().sink { [weak self] set in
            self?.windows.disabledScreens = set
            self?.clock.refresh()
        }.store(in: &bag)

        settings.$panorama.dropFirst().sink { [weak self] on in self?.windows.panorama = on }.store(in: &bag)

        settings.$autoLocation.dropFirst().removeDuplicates().sink { [weak self] on in
            self?.locator.setAutomatic(on)
        }.store(in: &bag)

        settings.$soundEnabled.dropFirst().removeDuplicates().sink { [weak self] on in
            self?.sound.setEnabled(on)
            self?.schedulePush()
        }.store(in: &bag)

        settings.$soundVolume.dropFirst().sink { [weak self] v in self?.sound.setVolume(v) }.store(in: &bag)

        settings.$wallpaperSync.dropFirst().removeDuplicates().sink { [weak self] on in
            guard let self else { return }
            // Defer one runloop turn so `effectiveSettings` sees the new value set.
            DispatchQueue.main.async { on ? self.wallpaper.start() : self.wallpaper.stop() }
        }.store(in: &bag)
    }

    /// @Published fires in willSet: re-read values on the next runloop turn, coalescing slider drags.
    private func schedulePush() {
        guard !pendingSettingsPush else { return }
        pendingSettingsPush = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.pendingSettingsPush = false
            if let snap = self.clock.snapshot { self.apply(snapshot: snap) }
        }
    }

    // MARK: System events

    private func observeSystem() {
        let ws = NSWorkspace.shared.notificationCenter
        func on(_ center: NotificationCenter, _ name: Notification.Name, _ block: @escaping () -> Void) {
            workspaceObservers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in block() })
        }
        on(ws, NSWorkspace.screensDidSleepNotification) { [weak self] in self?.screensAsleep = true; self?.updateGlobalPause() }
        on(ws, NSWorkspace.screensDidWakeNotification) { [weak self] in self?.screensAsleep = false; self?.updateGlobalPause() }
        on(ws, NSWorkspace.sessionDidResignActiveNotification) { [weak self] in self?.sessionInactive = true; self?.updateGlobalPause() }
        on(ws, NSWorkspace.sessionDidBecomeActiveNotification) { [weak self] in self?.sessionInactive = false; self?.updateGlobalPause() }
        on(ws, NSWorkspace.didWakeNotification) { [weak self] in
            guard let self else { return }
            // A preview forgotten before sleep would show the wrong sky from now on.
            self.clock.returnToNow()
            self.wallpaper.update()
            self.weather.wake()
            self.locator.requestOnce()
        }
        on(ws, NSWorkspace.activeSpaceDidChangeNotification) { [weak self] in
            self?.windows.updatePause()
            self?.wallpaper.spaceChanged()
        }
        on(.default, .NSSystemClockDidChange) { [weak self] in self?.clock.refresh() }
        on(.default, .NSSystemTimeZoneDidChange) { [weak self] in
            TimeZone.ReferenceType.resetSystemTimeZone()
            self?.clock.refresh()
            self?.locator.requestOnce()     // travelling
        }
        appearanceObservation = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async {
                guard let self, self.settings.render.followDarkMode else { return }
                self.schedulePush()
                self.wallpaper.update()
            }
        }

        let dist = DistributedNotificationCenter.default()
        on(dist, Self.showPanelNotification) { [weak self] in self?.showPopover() }
        on(dist, Notification.Name("com.apple.screenIsLocked")) { [weak self] in self?.screenLocked = true; self?.updateGlobalPause() }
        on(dist, Notification.Name("com.apple.screenIsUnlocked")) { [weak self] in self?.screenLocked = false; self?.updateGlobalPause() }

        on(.default, NSApplication.didChangeScreenParametersNotification) { [weak self] in
            guard let self else { return }
            self.windows.rebuild()
            self.wallpaper.screensChanged()
            self.clock.refresh()
        }
        readPauseState()
    }

    /// The real state instead of the last notification: one lost during sleep would keep the sky frozen.
    private func readPauseState() {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        screenLocked = session?["CGSSessionScreenIsLocked"] as? Bool ?? false
        sessionInactive = !(session?[kCGSessionOnConsoleKey as String] as? Bool ?? true)
        screensAsleep = CGDisplayIsAsleep(CGMainDisplayID()) != 0
        updateGlobalPause()
    }

    private func updateGlobalPause() {
        // Before the check below: a locked screen that wakes up shows the wallpaper, so it needs a new picture.
        wallpaper.isPaused = screensAsleep || sessionInactive
        let paused = screensAsleep || sessionInactive || screenLocked
        guard paused != windows.globallyPaused else { return }
        windows.globallyPaused = paused
        sound.suspended = paused
        if !paused { clock.refresh() }
    }
}
