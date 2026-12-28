// Gökyüzü — fully procedural ambient sound (no audio files).
// Day: wind with gusts. Night: crickets. Sea horizon: gentle waves. Live weather: rain or snow. All crossfaded.

import AVFoundation
import CoreAudio

/// Levels the synth moves towards. The main thread writes and the audio thread reads them through a raw pointer:
/// each is an aligned 32-bit value that means something on its own, so no lock is needed on the audio thread.
final class SynthTargets {
    struct Values {
        var master: Float = 0, wind: Float = 0, crickets: Float = 0, sea: Float = 0, rain: Float = 0, snow: Float = 0
    }
    let pointer: UnsafeMutablePointer<Values>
    init() { pointer = .allocate(capacity: 1); pointer.initialize(to: Values()) }
    deinit { pointer.deallocate() }
}

/// Real-time synth; levels are smoothed per sample.
final class AmbientSynth {
    let sampleRate: Float
    private let targets: SynthTargets

    // Smoothed values.
    private var master: Float = 0
    private var wind: Float = 0
    private var crickets: Float = 0
    private var sea: Float = 0
    private var rain: Float = 0
    private var snow: Float = 0
    private let masterStep: Float
    private let mixK: Float

    // Noise.
    private var rng: UInt32 = 0x9E37_79B9
    private var brownL: Float = 0, brownR: Float = 0
    private var pinkL = PinkState(), pinkR = PinkState()

    // Wind.
    private var gust: Float = 0.5
    private var gustTarget: Float = 0.5
    private var gustCountdown = 0
    private var windLFO: Float = 0
    private var windSVF_L = SVF(), windSVF_R = SVF()
    private var windCoef: Float = 0.05
    private var controlCountdown = 0

    // Crickets.
    private var voices: [Cricket] = []

    // Sea.
    private var waveT: Float = 0
    private var waveLen: Float = 9
    private var wavePeak: Float = 0.8
    private var seaEnv: Float = 0
    private var seaLP_L: Float = 0, seaLP_R: Float = 0
    private var seaHP_L: Float = 0, seaHP_R: Float = 0
    private var seaCoef: Float = 0.05

    // Rain and snow.
    private var rainLP_L: Float = 0, rainLP_R: Float = 0
    private var rainHP_L: Float = 0, rainHP_R: Float = 0
    private var rainBody_L: Float = 0, rainBody_R: Float = 0
    private var snowLP_L: Float = 0, snowLP_R: Float = 0
    private let rainLPCoef: Float, rainHPCoef: Float, rainBodyCoef: Float, snowCoef: Float
    private var drops = [RainDrop](repeating: RainDrop(), count: 16)    // fixed size: never grows on the audio thread
    private var nextDrop = 0

    init(sampleRate: Float, targets: SynthTargets) {
        self.sampleRate = sampleRate
        self.targets = targets
        masterStep = 1.5 / sampleRate       // full volume to silence in under a second
        func coef(_ hz: Float) -> Float { 1 - expf(-2 * .pi * hz / sampleRate) }
        rainLPCoef = coef(6500); rainHPCoef = coef(900); rainBodyCoef = coef(420); snowCoef = coef(300)
        mixK = 1 / (3.0 * sampleRate)
        voices = [
            Cricket(freq: 4550, pan: 0.25, amp: 0.170, interval: 0.82, pulses: 3, sampleRate: sampleRate, seed: 1),
            Cricket(freq: 4870, pan: 0.78, amp: 0.140, interval: 0.67, pulses: 4, sampleRate: sampleRate, seed: 2),
            Cricket(freq: 4280, pan: 0.52, amp: 0.080, interval: 1.10, pulses: 3, sampleRate: sampleRate, seed: 3),
            Cricket(freq: 5150, pan: 0.10, amp: 0.055, interval: 0.95, pulses: 5, sampleRate: sampleRate, seed: 4),
        ]
    }

    @inline(__always) private func random01() -> Float {
        rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5
        return Float(rng) * (1.0 / 4_294_967_296.0)
    }

    @inline(__always) private func white() -> Float { random01() * 2 - 1 }

    func render(frames: Int, left: UnsafeMutablePointer<Float>, right: UnsafeMutablePointer<Float>) -> Bool {
        let t = targets.pointer.pointee
        if master < 0.0001 && t.master < 0.0001 {
            master = 0
            for i in 0..<frames { left[i] = 0; right[i] = 0 }
            return true   // silence
        }
        let dt = 1 / sampleRate
        for i in 0..<frames {
            master += max(-masterStep, min(masterStep, t.master - master))
            wind += (t.wind - wind) * mixK
            crickets += (t.crickets - crickets) * mixK
            sea += (t.sea - sea) * mixK
            rain += (t.rain - rain) * mixK
            snow += (t.snow - snow) * mixK

            // Control-rate updates (every 64 samples).
            if controlCountdown <= 0 {
                controlCountdown = 64
                updateControl(step: 64 * dt)
            }
            controlCountdown -= 1

            var l: Float = 0, r: Float = 0

            // Wind: brown noise through a slowly moving resonant band-pass, plus low rumble.
            if wind > 0.0005 {
                brownL = (brownL + 0.02 * white()) * 0.997
                brownR = (brownR + 0.02 * white()) * 0.997
                let inL = brownL * 3.2 + pinkL.next(white()) * 0.25
                let inR = brownR * 3.2 + pinkR.next(white()) * 0.25
                windSVF_L.process(inL, f: windCoef, q: 0.55)
                windSVF_R.process(inR, f: windCoef * 1.07, q: 0.55)
                let amp = (0.25 + 0.75 * gust) * wind * 1.1
                l += (windSVF_L.band * 0.9 + windSVF_L.low * 0.35) * amp
                r += (windSVF_R.band * 0.9 + windSVF_R.low * 0.35) * amp
            }

            // Crickets.
            if crickets > 0.0005 {
                for v in voices.indices {
                    let s = voices[v].next(rng: &rng) * crickets
                    l += s * (1 - voices[v].pan)
                    r += s * voices[v].pan
                }
            }

            // Sea: low-passed noise swelling with each wave + foam hiss on the crest.
            if sea > 0.0005 {
                let nL = pinkL.next(white()), nR = pinkR.next(white())
                seaLP_L += (nL - seaLP_L) * seaCoef
                seaLP_R += (nR - seaLP_R) * seaCoef
                seaHP_L += (nL - seaHP_L) * 0.35
                seaHP_R += (nR - seaHP_R) * 0.35
                let body = (0.18 + 0.82 * seaEnv)
                let foam = seaEnv * seaEnv * 0.22
                l += (seaLP_L * 2.4 * body + (nL - seaHP_L) * foam) * sea * 0.6
                r += (seaLP_R * 2.4 * body + (nR - seaHP_R) * foam) * sea * 0.6
            }

            // Rain: a steady band of hiss, a low patter when heavy, and single drops close by.
            if rain > 0.0005 {
                let wL = white(), wR = white()
                rainLP_L += (wL - rainLP_L) * rainLPCoef
                rainLP_R += (wR - rainLP_R) * rainLPCoef
                rainHP_L += (rainLP_L - rainHP_L) * rainHPCoef
                rainHP_R += (rainLP_R - rainHP_R) * rainHPCoef
                rainBody_L += (wL - rainBody_L) * rainBodyCoef
                rainBody_R += (wR - rainBody_R) * rainBodyCoef
                let hiss = rain * 0.3 * (0.85 + 0.3 * gust)
                let body = rain * rain * 0.9
                l += (rainLP_L - rainHP_L) * hiss + rainBody_L * body
                r += (rainLP_R - rainHP_R) * hiss + rainBody_R * body
                if random01() < (12 + 90 * rain) * dt { startDrop() }
            }
            for d in drops.indices where drops[d].env > 0.0005 {
                let s = drops[d].next() * rain
                l += s * (1 - drops[d].pan)
                r += s * drops[d].pan
            }

            // Snow: only a soft, dark hush.
            if snow > 0.0005 {
                snowLP_L += (white() - snowLP_L) * snowCoef
                snowLP_R += (white() - snowLP_R) * snowCoef
                l += snowLP_L * snow * (0.4 + 0.3 * gust)
                r += snowLP_R * snow * (0.4 + 0.3 * gust)
            }

            // Gentle limiter.
            l *= master; r *= master
            left[i] = l / (1 + abs(l))
            right[i] = r / (1 + abs(r))
        }
        return false
    }

    private func startDrop() {
        guard drops[nextDrop].env <= 0.0005 else { return }     // still ringing: skip rather than cut it off
        let size = random01()
        drops[nextDrop] = RainDrop(step: (1400 + 3800 * (1 - size)) / sampleRate * 2 * .pi,
                                   decay: expf(-1 / ((0.003 + 0.007 * size) * sampleRate)),
                                   env: 0.05 + 0.13 * random01() * random01(), pan: random01())
        nextDrop = (nextDrop + 1) % drops.count
    }

    private func updateControl(step: Float) {
        // Gusts: new random target every 1.5…5 s, approached slowly.
        gustCountdown -= 64
        if gustCountdown <= 0 {
            gustTarget = 0.15 + random01() * 0.85
            gustCountdown = Int((1.5 + random01() * 3.5) * sampleRate)
        }
        gust += (gustTarget - gust) * min(1, step / 1.6)
        windLFO += step * 0.07
        if windLFO > 1 { windLFO -= 1 }
        let cutoff = 220 + 950 * gust + 140 * sinf(windLFO * 2 * .pi)
        windCoef = 2 * sinf(.pi * min(cutoff, sampleRate / 8) / sampleRate)

        // Waves: rise ~35 % of the period, then a long decay.
        waveT += step
        if waveT >= waveLen {
            waveT = 0
            waveLen = 7 + random01() * 5
            wavePeak = 0.55 + random01() * 0.45
        }
        let p = waveT / waveLen
        let env: Float
        if p < 0.35 {
            let x = p / 0.35
            env = x * x * (3 - 2 * x)
        } else {
            let x = (p - 0.35) / 0.65
            env = expf(-3.2 * x) * (1 - x * 0.2)
        }
        seaEnv = env * wavePeak
        let seaCut = 260 + 1600 * seaEnv
        seaCoef = 1 - expf(-2 * .pi * seaCut / sampleRate)
    }
}

/// One rain drop: a short decaying tone that starts at zero, so it never clicks.
private struct RainDrop {
    var step: Float = 0
    var decay: Float = 0
    var env: Float = 0
    var pan: Float = 0.5
    var phase: Float = 0
    @inline(__always) mutating func next() -> Float {
        phase += step
        env *= decay
        return sinf(phase) * env
    }
}

/// Chamberlin state-variable filter.
private struct SVF {
    var low: Float = 0
    var band: Float = 0
    @inline(__always) mutating func process(_ x: Float, f: Float, q: Float) {
        low += f * band
        let high = x - low - q * band
        band += f * high
    }
}

/// Paul Kellet's economy pink noise.
private struct PinkState {
    var b0: Float = 0, b1: Float = 0, b2: Float = 0
    @inline(__always) mutating func next(_ w: Float) -> Float {
        b0 = 0.99765 * b0 + w * 0.0990460
        b1 = 0.96300 * b1 + w * 0.2965164
        b2 = 0.57000 * b2 + w * 1.0526913
        return (b0 + b1 + b2 + w * 0.1848) * 0.25
    }
}

/// One cricket: short chirps of a few sine pulses at ~4–5 kHz.
private struct Cricket {
    let freq: Float
    let pan: Float
    let amp: Float
    let interval: Float
    let pulses: Int
    let sampleRate: Float
    private var phase: Float = 0
    private var t: Int = 0                 // samples into current chirp
    private var nextChirp: Int
    private var active = true
    private let pulseLen: Int
    private let onLen: Int

    init(freq: Float, pan: Float, amp: Float, interval: Float, pulses: Int, sampleRate: Float, seed: Int) {
        self.freq = freq; self.pan = pan; self.amp = amp; self.interval = interval
        self.pulses = pulses; self.sampleRate = sampleRate
        pulseLen = Int(0.024 * sampleRate)
        onLen = Int(0.013 * sampleRate)
        nextChirp = Int(Float(seed) * 0.21 * sampleRate)
        t = -nextChirp
    }

    @inline(__always) mutating func next(rng: inout UInt32) -> Float {
        t += 1
        if t >= nextChirp {
            rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5
            let r = Float(rng) * (1.0 / 4_294_967_296.0)
            t = 0
            nextChirp = Int(interval * (0.85 + 0.3 * r) * sampleRate)
            // Occasionally rest for a chirp, like real crickets.
            active = r > 0.12
        }
        guard active, t >= 0, t < pulses * pulseLen else { return 0 }
        let pos = t % pulseLen
        guard pos < onLen else { return 0 }
        let e = sinf(.pi * Float(pos) / Float(onLen))
        phase += freq / sampleRate
        if phase > 1 { phase -= 1 }
        return sinf(phase * 2 * .pi) * e * e * amp
    }
}

// MARK: - Engine wrapper

/// Main-thread API. The audio engine itself lives on its own queue: starting it can block (Bluetooth outputs).
final class AmbientSound {
    private(set) var enabled = false
    /// True while the Mac is locked or asleep: the engine stops completely.
    var suspended = false { didSet { if suspended != oldValue { reconcile() } } }

    private let targets = SynthTargets()
    private lazy var player = SynthPlayer(targets: targets)
    private var isPlaying = false
    private var stopWork: DispatchWorkItem?
    private var volume: Float = 0.5
    private var sunAltitudeDeg: Double = 30
    private var seaHorizon = false
    private var rain: Float = 0
    private var snow: Float = 0

    private static let fadeOut: TimeInterval = 1.2

    func setEnabled(_ on: Bool) {
        enabled = on
        reconcile()
    }

    func setVolume(_ v: Double) {
        volume = Float(min(1, max(0, v)))
        reconcile()
    }

    func update(sunAltitudeDeg alt: Double, horizon: HorizonStyle, weather: WeatherInfo?) {
        sunAltitudeDeg = alt
        seaHorizon = horizon == .sea
        let level = Self.precipitationLevel(weather?.precipitation ?? 0)
        let isSnow = weather?.isSnow ?? false
        rain = isSnow ? 0 : level
        snow = isSnow ? level : 0
        applyTargets()
    }

    /// 0 when dry, about 0.35 for drizzle (0.2 mm/h), 0.6 for rain (2 mm/h), 1 from 12 mm/h.
    static func precipitationLevel(_ mmPerHour: Double) -> Float {
        mmPerHour < 0.05 ? 0 : Float(min(1, pow(mmPerHour / 12, 0.27)))
    }

    private func applyTargets() {
        let night = smoothstep(-2, -10, sunAltitudeDeg)
        let dayWind = 0.3 + 0.7 * smoothstep(-8, 3, sunAltitudeDeg)
        let t = targets.pointer
        t.pointee.sea = seaHorizon ? 1 : 0
        t.pointee.wind = Float(dayWind * (seaHorizon ? 0.45 : 1)) * (1 - 0.4 * max(rain, snow))
        // Crickets go quiet in the rain and do not sing in snow.
        t.pointee.crickets = Float(night * (seaHorizon ? 0.5 : 1)) * (snow > 0 ? 0 : max(0, 1 - 1.6 * rain))
        t.pointee.rain = rain
        t.pointee.snow = snow
        // Perceptual volume curve.
        t.pointee.master = isPlaying ? volume * volume * 1.4 : 0
    }

    private func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - e0) / (e1 - e0)))
        return t * t * (3 - 2 * t)
    }

    /// Starts the engine when there is something to hear; otherwise fades out, then stops it.
    private func reconcile() {
        let wanted = enabled && !suspended && volume > 0.001
        if wanted != isPlaying {
            isPlaying = wanted
            stopWork?.cancel()
            stopWork = nil
            if wanted {
                player.start()
            } else {
                let work = DispatchWorkItem { [weak self] in self?.player.stop() }
                stopWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.fadeOut, execute: work)
            }
        }
        applyTargets()
    }
}

/// Owns the AVAudioEngine; everything after init runs on `queue`.
private final class SynthPlayer {
    private let targets: SynthTargets
    private let queue = DispatchQueue(label: "com.gokyuzu.sound", qos: .userInitiated)
    private var engine: AVAudioEngine?
    private var shouldRun = false
    private var configObserver: NSObjectProtocol?
    private var rebuildWork: DispatchWorkItem?
    private var failures = 0

    init(targets: SynthTargets) {
        self.targets = targets
        queue.async { [self] in
            // Also covers the case where no output existed when the engine was started.
            var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                     mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
            AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, queue) { [weak self] _, _ in
                self?.rebuildSoon()
            }
        }
    }

    func start() {
        queue.async { [self] in
            shouldRun = true
            failures = 0
            if engine?.isRunning != true { build() }
        }
    }

    func stop() {
        queue.async { [self] in
            shouldRun = false
            tearDown()
        }
    }

    /// One output change arrives as several notifications: rebuild once, with the new sample rate.
    private func rebuildSoon(after delay: TimeInterval = 0.3) {
        guard shouldRun else { return }
        rebuildWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.shouldRun else { return }
            self.build()
        }
        rebuildWork = work
        queue.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func tearDown() {
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        configObserver = nil
        engine?.stop()
        engine = nil
    }

    private func build() {
        tearDown()
        let engine = AVAudioEngine()
        let rate = engine.outputNode.outputFormat(forBus: 0).sampleRate
        // Rate 0: no output device right now. The listener above tries again when one appears.
        guard rate > 0, let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) else { return }
        let synth = AmbientSynth(sampleRate: Float(rate), targets: targets)
        let node = AVAudioSourceNode(format: format) { isSilence, _, frameCount, bufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(bufferList)
            guard abl.count >= 2,
                  let l = abl[0].mData?.assumingMemoryBound(to: Float.self),
                  let r = abl[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            isSilence.pointee = ObjCBool(synth.render(frames: Int(frameCount), left: l, right: r))
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        configObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                                                                object: engine, queue: nil) { [weak self] _ in
            self?.queue.async { self?.rebuildSoon() }
        }
        do {
            engine.prepare()
            try engine.start()
            self.engine = engine
            failures = 0
        } catch {
            NSLog("Gökyüzü: ses başlatılamadı: \(error.localizedDescription)")
            tearDown()
            // Right after waking the output may not be ready yet.
            failures += 1
            if failures <= 3 { rebuildSoon(after: 2) }
        }
    }
}
