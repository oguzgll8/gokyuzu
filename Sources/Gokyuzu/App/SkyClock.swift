// Gökyüzü — clock / engine: real time + scrub offset + "Günü oynat" demo.

import Foundation
import Combine

final class SkyClock: ObservableObject {
    @Published private(set) var displayDate = Date()
    @Published private(set) var snapshot: SkySnapshot?
    @Published private(set) var day: DayInfo?
    @Published private(set) var isDemo = false
    @Published private(set) var isScrubbing = false
    /// Shown time − real time. 0 = live.
    @Published private(set) var offset: TimeInterval = 0

    var isLive: Bool { !isDemo && abs(offset) < 1 }

    var location: GeoLocation { didSet { if location != oldValue { tick(force: true) } } }
    /// Called with every new snapshot (push to views / audio).
    var onSnapshot: ((SkySnapshot) -> Void)?
    /// When this returns true (everything paused, panel closed) the 2 s tick skips work.
    var isIdle: () -> Bool = { false }
    /// Called instead of a full update on an idle tick, with the date that would be shown.
    var onIdleTick: ((Date) -> Void)?

    private var timer: Timer?
    private var fastMode = false
    private var demoStartUptime: TimeInterval = 0     // not wall time: the clock may be changed meanwhile
    private var demoDisplayStart = Date()

    static let slowInterval: TimeInterval = 2
    static let fastInterval: TimeInterval = 1.0 / 20
    static let demoDuration: TimeInterval = 60        // one whole day in a minute

    init(location: GeoLocation) {
        self.location = location
    }

    func start() {
        tick(force: true)
        schedule()
    }

    // MARK: Scrubbing

    func beginScrub() {
        if isDemo { stopDemo(returnToNow: false) }
        isScrubbing = true
        schedule()
    }

    /// Show an absolute time (keeps flowing in real time afterwards).
    func scrub(to date: Date) {
        // The right edge is midnight: stay a minute before it, or the next tick would be tomorrow.
        let last = isScrubbing ? day?.end.addingTimeInterval(-60) : nil
        offset = min(date, last ?? date).timeIntervalSinceNow
        tick(force: true)
    }

    func endScrub() {
        isScrubbing = false
        schedule()
        tick(force: true)
    }

    func returnToNow() {
        if isDemo { stopDemo(returnToNow: true); return }
        offset = 0
        tick(force: true)
    }

    // MARK: Demo

    func toggleDemo() {
        isDemo ? stopDemo(returnToNow: true) : startDemo()
    }

    func startDemo() {
        guard let day else { return }
        demoStartUptime = ProcessInfo.processInfo.systemUptime
        demoDisplayStart = day.start
        isDemo = true
        schedule()
        tick(force: true)
    }

    func stopDemo(returnToNow: Bool) {
        guard isDemo else { return }
        isDemo = false
        offset = returnToNow ? 0 : displayDate.timeIntervalSinceNow
        schedule()
        tick(force: true)
    }

    // MARK: Engine

    /// Force an immediate recompute (wake, settings change, screens resumed).
    func refresh() { tick(force: true) }

    private func schedule() {
        let fast = isDemo || isScrubbing
        if timer != nil && fast == fastMode { return }
        fastMode = fast
        timer?.invalidate()
        let t = Timer(timeInterval: fast ? Self.fastInterval : Self.slowInterval, repeats: true) { [weak self] _ in
            self?.tick(force: false)
        }
        t.tolerance = fast ? 0.005 : 0.3
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick(force: Bool) {
        let now = Date()
        if !force && !fastMode && isIdle() {
            onIdleTick?(now.addingTimeInterval(offset))
            return
        }
        let date: Date
        if isDemo {
            let progress = (ProcessInfo.processInfo.systemUptime - demoStartUptime) / Self.demoDuration
            if progress >= 1 {
                isDemo = false
                offset = 0
                schedule()
                date = now
            } else {
                let length = day?.length ?? 86400
                date = demoDisplayStart.addingTimeInterval(progress * length)
            }
        } else {
            date = now.addingTimeInterval(offset)
        }

        let loc = location
        let dayKey = DayInfo.key(for: date, location: loc)
        // During the demo or a drag, keep the day it started on (the curve should not jump at midnight).
        if day?.key != dayKey && !((isDemo || isScrubbing) && day != nil) {
            day = DayInfo(date: date, location: loc)
        }
        let snap = Astronomy.snapshot(date: date, location: loc)
        displayDate = date
        snapshot = snap
        onSnapshot?(snap)
    }
}
