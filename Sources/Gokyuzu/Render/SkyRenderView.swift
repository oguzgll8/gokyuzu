// Gökyüzü — live sky view (MTKView-backed), on-demand rendering with smooth transitions.
//
// Frame pacing:
//   * Static (day, low power, or nothing animating): the MTKView is paused and only redraws when
//     update()/resize/canvasRect asks for it. The heavy sky is cached in a texture, so a redraw that
//     only changes stars is a cheap blit + sprites.
//   * Transition (~1 s after a significant update, e.g. scrubbing or a setting change): continuous at
//     min(maxFPS, 30), then back to static.
//   * Night twinkle and rain/snow: continuous at min(maxFPS, 15); only the overlay is redrawn, the sky comes from cache.
//   * Shooting stars: a one-shot timer wakes the view for the ~1 s a meteor is visible (min(maxFPS, 30)).
//   * setPaused(true) stops the display link and all timers.

import AppKit
import Metal
import MetalKit
import QuartzCore
import simd

public final class SkyRenderView: NSView, MTKViewDelegate {
    /// Portion of the combined virtual canvas this view shows, normalized 0…1 (origin bottom-left).
    public var canvasRect: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1) {
        didSet { if canvasRect != oldValue { requestRedraw() } }
    }

    private let core = SkyRendererCore.shared
    private var mtkView: MTKView?
    private var resources: SkyTargetResources?

    private var settings = RenderSettings()
    private var hasSnapshot = false
    private var paused = false

    // transition state
    private var fromState: SkyVisualState?
    private var toState: SkyVisualState?
    private var transitionStart: CFTimeInterval = 0
    private var transitionEnd: CFTimeInterval = 0
    private let transitionDuration: CFTimeInterval = 1.0

    // star / planet positions (CPU copies for blending mid-transition)
    private var starsPrev: [SIMD4<Float>] = []
    private var starsCur: [SIMD4<Float>] = []
    private var planetsPrev: [(SIMD4<Float>, SIMD4<Float>)] = []
    private var planetsCur: [(SIMD4<Float>, SIMD4<Float>)] = []

    // pacing
    private var currentFPS = 0
    private var lastFrameTime: CFTimeInterval = 0
    private var lastDrawnFinal = true

    // shooting stars
    private struct Meteor {
        var start: CFTimeInterval
        var duration: Double
        var origin: SIMD2<Double>   // view px
        var dir: SIMD2<Double>
        var length: Double          // px
        var brightness: Double
    }
    private var meteor: Meteor?
    private var nextMeteorTime: CFTimeInterval?
    private var meteorTimer: Timer?
    private var rng = SystemRandomNumberGenerator()

    // MARK: init

    public override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        commonInit()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        commonInit()
    }

    private func commonInit() {
        wantsLayer = true
        layer?.backgroundColor = NSColor(srgbRed: 0.03, green: 0.05, blue: 0.11, alpha: 1).cgColor
        guard let core = core else { return }
        let v = MTKView(frame: bounds, device: core.device)
        v.autoresizingMask = [.width, .height]
        v.delegate = self
        v.colorPixelFormat = SkyRendererCore.colorFormat
        v.framebufferOnly = true
        v.autoResizeDrawable = true
        v.isPaused = true
        v.enableSetNeedsDisplay = true
        v.preferredFramesPerSecond = 30
        v.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        v.layer?.isOpaque = true
        addSubview(v)
        mtkView = v
        resources = SkyTargetResources(core: core)
    }

    public override var isOpaque: Bool { true }

    // MARK: public API

    public func update(snapshot: SkySnapshot, settings newSettings: RenderSettings) {
        let now = CACurrentMediaTime()
        var target = SkyVisualState(snapshot: snapshot, settings: newSettings)
        let current = displayedState(at: now)
        let midTransition = fromState != nil && now < transitionEnd
        let e = midTransition ? easedProgress(now) : 1

        // horizon style cross-fade bookkeeping
        if let cur = current {
            if cur.horizonTo == newSettings.horizon {
                target.horizonFrom = cur.horizonFrom
                target.horizonTo = cur.horizonTo
                target.horizonMix = 1
            } else {
                target.horizonFrom = cur.dominantHorizon
                target.horizonTo = newSettings.horizon
                target.horizonMix = 1
            }
        }

        let newStars = SkyGPUData.stars(snapshot)
        let newPlanets = SkyGPUData.planets(snapshot.planets)
        let animate: Bool
        if let cur = current, !newSettings.lowPower {
            var from = cur
            if target.horizonFrom != cur.horizonFrom || target.horizonTo != cur.horizonTo {
                from.horizonFrom = target.horizonFrom
                from.horizonTo = target.horizonTo
                from.horizonMix = 0
            }
            animate = SkyVisualState.isSignificant(from: from, to: target)
            if animate { fromState = from }
        } else {
            animate = false
        }

        if animate {
            // blend the star field from where it is currently displayed
            if midTransition && starsPrev.count == starsCur.count {
                starsPrev = SkyRenderView.blend(starsPrev, starsCur, Float(e))
            } else {
                starsPrev = starsCur
            }
            if starsPrev.count != newStars.count { starsPrev = newStars }
            planetsPrev = planetsCur.count == newPlanets.count ? currentPlanets(e) : newPlanets
            transitionStart = now
            transitionEnd = now + transitionDuration
        } else {
            fromState = nil
            transitionEnd = 0
            starsPrev = newStars
            planetsPrev = newPlanets
        }
        starsCur = newStars
        planetsCur = newPlanets
        toState = target
        settings = newSettings
        hasSnapshot = true
        resources?.setStars(current: starsCur, previous: animate ? starsPrev : nil)
        resources?.setLines(SkyGPUData.lines(snapshot))

        updateMeteorEligibility(now)
        updatePacing()
        requestRedraw()
    }

    public func setPaused(_ p: Bool) {
        guard p != paused else { return }
        paused = p
        if p {
            meteor = nil
            nextMeteorTime = nil
        }
        updatePacing()
        if !p { requestRedraw() }
    }

    /// Test hook: schedule a shooting star right away (if the sky is dark enough).
    func debugTriggerMeteor() {
        guard meteorsEligible else { return }
        nextMeteorTime = CACurrentMediaTime()
        meteorTimerFired()
    }

    /// Test hook: current display-link rate (0 = on-demand / static).
    var debugCurrentFPS: Int { currentFPS }
    /// Test hook: number of frames actually encoded and presented.
    private(set) var debugFrameCount = 0

    // MARK: state helpers

    private func easedProgress(_ now: CFTimeInterval) -> Double {
        let t = skyClamp((now - transitionStart) / transitionDuration, 0, 1)
        return t * t * (3 - 2 * t)
    }

    private func displayedState(at now: CFTimeInterval) -> SkyVisualState? {
        guard let to = toState else { return nil }
        guard let from = fromState, now < transitionEnd else { return to }
        return SkyVisualState.lerp(from, to, easedProgress(now))
    }

    private static func blend(_ a: [SIMD4<Float>], _ b: [SIMD4<Float>], _ t: Float) -> [SIMD4<Float>] {
        var out = b
        for i in 0..<min(a.count, b.count) {
            let p = a[i], c = b[i]
            var d = c.y - p.y
            d -= 2 * Float.pi * floor((d + Float.pi) / (2 * Float.pi))
            out[i] = SIMD4(p.x + (c.x - p.x) * t, p.y + d * t, c.z, c.w)
        }
        return out
    }

    private func currentPlanets(_ t: Double) -> [(SIMD4<Float>, SIMD4<Float>)] {
        guard planetsPrev.count == planetsCur.count else { return planetsCur }
        let tf = Float(t)
        return zip(planetsPrev, planetsCur).map { p, c in
            var d = c.0.y - p.0.y
            d -= 2 * Float.pi * floor((d + Float.pi) / (2 * Float.pi))
            return (SIMD4(p.0.x + (c.0.x - p.0.x) * tf, p.0.y + d * tf, c.0.z, 0), c.1)
        }
    }

    private var twinkleActive: Bool {
        guard let s = toState, !settings.lowPower, settings.twinkle, settings.showStars else { return false }
        return s.sunAltDeg < -4 && settings.starBrightness > 0.01
    }

    /// Rain / snow particles animate at the twinkle rate (overlay only; the sky stays cached).
    private var precipActive: Bool {
        guard let s = toState, !settings.lowPower else { return false }
        return s.precip > 0.05
    }

    private var meteorsEligible: Bool {
        guard let s = toState, !paused, !settings.lowPower, settings.shootingStars, settings.showStars else { return false }
        return s.sunAltDeg < -12
    }

    // MARK: pacing

    private func updatePacing() {
        guard let v = mtkView else { return }
        let now = CACurrentMediaTime()
        let cap = max(1, min(settings.maxFPS, 30))
        var fps = 0
        if !paused && hasSnapshot && window != nil {
            if now < transitionEnd || meteor != nil { fps = cap }
            else if twinkleActive || precipActive { fps = min(cap, 15) }
        }
        if fps > 0 {
            v.enableSetNeedsDisplay = false
            v.preferredFramesPerSecond = fps
            v.isPaused = false
        } else {
            v.isPaused = true
            v.enableSetNeedsDisplay = true
            if !lastDrawnFinal && !paused && hasSnapshot { v.needsDisplay = true }
        }
        currentFPS = fps
        scheduleMeteorTimer(now)
    }

    private func requestRedraw() {
        guard !paused, hasSnapshot, let v = mtkView else { return }
        if currentFPS == 0 { v.needsDisplay = true }
    }

    // MARK: shooting stars

    private func updateMeteorEligibility(_ now: CFTimeInterval) {
        if meteorsEligible {
            if nextMeteorTime == nil { nextMeteorTime = now + Double.random(in: 45...150, using: &rng) }
        } else {
            nextMeteorTime = nil
            meteor = nil
        }
    }

    private func scheduleMeteorTimer(_ now: CFTimeInterval) {
        meteorTimer?.invalidate()
        meteorTimer = nil
        // While twinkling the display link already runs and checks the time itself.
        guard currentFPS == 0, meteor == nil, let next = nextMeteorTime, meteorsEligible else { return }
        let delay = max(0.05, next - now)
        let t = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            self?.meteorTimerFired()
        }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        meteorTimer = t
    }

    private func meteorTimerFired() {
        meteorTimer = nil
        let now = CACurrentMediaTime()
        spawnMeteorIfDue(now)
        updatePacing()
    }

    private func spawnMeteorIfDue(_ now: CFTimeInterval) {
        guard meteor == nil, let next = nextMeteorTime, now >= next, meteorsEligible,
              let v = mtkView else { return }
        nextMeteorTime = now + Double.random(in: 60...180, using: &rng)
        let size = v.drawableSize
        guard size.width > 10, size.height > 10 else { return }
        let scale = pixelScale
        let ox = Double.random(in: 0.12...0.88, using: &rng) * Double(size.width)
        let oy = Double.random(in: 0.50...0.92, using: &rng) * Double(size.height)
        let ang = Double.random(in: 200...340, using: &rng) * skyDeg
        let len = Double.random(in: 90...210, using: &rng) * scale
        meteor = Meteor(start: now, duration: Double.random(in: 0.55...0.95, using: &rng),
                        origin: SIMD2(ox, oy), dir: SIMD2(cos(ang), sin(ang)), length: len,
                        brightness: Double.random(in: 0.55...1.0, using: &rng))
    }

    private func meteorDraws(_ now: CFTimeInterval) -> [SkyMeteorDraw] {
        guard let m = meteor else { return [] }
        let p = (now - m.start) / m.duration
        if p >= 1 { meteor = nil; return [] }
        let travel = 1 - pow(1 - p, 1.6)
        let head = m.origin + m.dir * m.length * travel
        let tailLen = m.length * 0.55 * min(1, p * 2.5) * (1 - 0.5 * p)
        let tail = head - m.dir * tailLen
        let alpha = pow(sin(Double.pi * min(1, p * 1.15)), 0.8) * m.brightness * settings.starBrightness
        return [SkyMeteorDraw(head: SIMD2(Float(head.x), Float(head.y)), tail: SIMD2(Float(tail.x), Float(tail.y)),
                              alpha: Float(max(0, alpha)), widthPx: Float(1.1 * pixelScale))]
    }

    // MARK: geometry

    private var pixelScale: Double {
        guard let v = mtkView, v.bounds.width > 0 else { return Double(window?.backingScaleFactor ?? 2) }
        return Double(v.drawableSize.width / v.bounds.width)
    }

    public override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updatePacing()
        requestRedraw()
    }

    public override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        requestRedraw()
    }

    // MARK: MTKViewDelegate

    public func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        resources?.invalidateBackground()
        requestRedraw()
    }

    public func draw(in view: MTKView) {
        guard !paused, hasSnapshot, let core = core, let res = resources else { return }
        let now = CACurrentMediaTime()
        if currentFPS > 0, now - lastFrameTime < 0.85 / Double(currentFPS) { return }
        if currentFPS > 0 { spawnMeteorIfDue(now) }
        guard let state = displayedState(at: now) else { return }
        let size = view.drawableSize
        guard size.width >= 1, size.height >= 1 else { return }
        guard let drawable = view.currentDrawable, let cb = core.queue.makeCommandBuffer() else { return }
        let transitioning = fromState != nil && now < transitionEnd
        let e = transitioning ? easedProgress(now) : 1
        let geo = SkyViewGeometry(canvasRect: canvasRect, pixelWidth: Double(size.width), pixelHeight: Double(size.height),
                                  pxScale: max(1, pixelScale))
        let planets = SkyGPUData.flatten(transitioning ? currentPlanets(e) : planetsCur)
        let hadMeteor = meteor != nil
        let inputs = SkyFrameInputs(state: state, geometry: geo,
                                    time: now.truncatingRemainder(dividingBy: 10_000),
                                    starInterp: e, planets: planets, meteors: meteorDraws(now))
        res.encode(cb, target: drawable.texture, inputs: inputs)
        cb.present(drawable)
        cb.commit()
        debugFrameCount += 1
        lastFrameTime = now
        if !transitioning && fromState != nil { fromState = nil }
        // leave continuous mode once the transition / meteor is over
        let wantsFPS: Int = {
            if now < transitionEnd || meteor != nil { return max(1, min(settings.maxFPS, 30)) }
            return (twinkleActive || precipActive) ? max(1, min(settings.maxFPS, 15)) : 0
        }()
        lastDrawnFinal = !transitioning
        if wantsFPS != currentFPS || (hadMeteor && meteor == nil) {
            DispatchQueue.main.async { [weak self] in self?.updatePacing() }
        }
    }
}
