// Gökyüzü — fully procedural ambient sound (no audio files).
// Day: wind with gusts. Night: crickets. Sea horizon: gentle waves. Crossfaded by sun altitude.

import AVFoundation

/// Real-time synth. Targets are written from the main thread (plain Float stores), smoothed per sample.
private final class AmbientSynth {
    let sampleRate: Float

    // Targets (main thread writes).
    var targetMaster: Float = 0
    var targetWind: Float = 0
    var targetCrickets: Float = 0
    var targetSea: Float = 0

    // Smoothed values.
    private var master: Float = 0
    private var wind: Float = 0
    private var crickets: Float = 0
    private var sea: Float = 0
    private let masterK: Float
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

    init(sampleRate: Float) {
        self.sampleRate = sampleRate
        masterK = 1 / (0.35 * sampleRate)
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
        let tM = targetMaster, tW = targetWind, tC = targetCrickets, tS = targetSea
        if master < 0.0001 && tM < 0.0001 {
            for i in 0..<frames { left[i] = 0; right[i] = 0 }
            return true   // silence
        }
        let dt = 1 / sampleRate
        for i in 0..<frames {
            master += (tM - master) * masterK
            wind += (tW - wind) * mixK
            crickets += (tC - crickets) * mixK
            sea += (tS - sea) * mixK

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

            // Gentle limiter.
            l *= master; r *= master
            left[i] = l / (1 + abs(l))
            right[i] = r / (1 + abs(r))
        }
        return false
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

final class AmbientSound {
    private var engine: AVAudioEngine?
    private var synth: AmbientSynth?
    private var stopWork: DispatchWorkItem?
    private var configObserver: NSObjectProtocol?

    private(set) var enabled = false
    private var volume: Float = 0.5
    private var sunAltitudeDeg: Double = 30
    private var seaHorizon = false

    func setEnabled(_ on: Bool) {
        guard on != enabled else { return }
        enabled = on
        if on { startEngine() } else { fadeOutAndStop() }
    }

    func setVolume(_ v: Double) {
        volume = Float(min(1, max(0, v)))
        applyTargets()
    }

    func update(sunAltitudeDeg alt: Double, horizon: HorizonStyle) {
        sunAltitudeDeg = alt
        seaHorizon = horizon == .sea
        applyTargets()
    }

    private func applyTargets() {
        guard let synth else { return }
        let night = smoothstep(-2, -10, sunAltitudeDeg)
        let dayWind = 0.3 + 0.7 * smoothstep(-8, 3, sunAltitudeDeg)
        synth.targetSea = seaHorizon ? 1 : 0
        synth.targetWind = Float(dayWind * (seaHorizon ? 0.45 : 1))
        synth.targetCrickets = Float(night * (seaHorizon ? 0.5 : 1))
        // Perceptual volume curve.
        synth.targetMaster = enabled ? volume * volume * 1.4 : 0
    }

    private func smoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
        let t = min(1, max(0, (x - e0) / (e1 - e0)))
        return t * t * (3 - 2 * t)
    }

    private func startEngine() {
        stopWork?.cancel()
        stopWork = nil
        if let engine, engine.isRunning { applyTargets(); return }

        let engine = AVAudioEngine()
        let outFormat = engine.outputNode.outputFormat(forBus: 0)
        let rate = outFormat.sampleRate > 0 ? outFormat.sampleRate : 48_000
        guard let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 2) else { return }
        let synth = self.synth?.sampleRate == Float(rate) ? self.synth! : AmbientSynth(sampleRate: Float(rate))
        let node = AVAudioSourceNode(format: format) { isSilence, _, frameCount, bufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(bufferList)
            guard abl.count >= 2,
                  let l = abl[0].mData?.assumingMemoryBound(to: Float.self),
                  let r = abl[1].mData?.assumingMemoryBound(to: Float.self) else { return noErr }
            let silent = synth.render(frames: Int(frameCount), left: l, right: r)
            isSilence.pointee = ObjCBool(silent)
            return noErr
        }
        engine.attach(node)
        engine.connect(node, to: engine.mainMixerNode, format: format)
        engine.mainMixerNode.outputVolume = 1
        self.synth = synth
        self.engine = engine
        applyTargets()
        do {
            engine.prepare()
            try engine.start()
        } catch {
            NSLog("Gökyüzü: ses başlatılamadı: \(error.localizedDescription)")
            self.engine = nil
            return
        }
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        configObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                                                                object: engine, queue: .main) { [weak self] _ in
            // Output device changed: rebuild the graph with the new sample rate.
            guard let self, self.enabled else { return }
            self.engine?.stop()
            self.engine = nil
            self.synth = nil
            self.startEngine()
        }
    }

    private func fadeOutAndStop() {
        applyTargets()     // master → 0, smoothed by the synth
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.enabled else { return }
            self.engine?.stop()
            self.engine = nil
            if let o = self.configObserver { NotificationCenter.default.removeObserver(o) }
            self.configObserver = nil
        }
        stopWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: work)
    }

    func shutdown() {
        enabled = false
        engine?.stop()
        engine = nil
    }
}
