// Gökyüzü — interpolable visual state + GPU uniform building (CPU side of the renderer).

import Foundation
import CoreGraphics
import simd

// MARK: - GPU uniform layouts (must match BGU / OVU / LUTU in SkyShaderSource)

struct BGUniforms: Equatable {
    var view = SIMD4<Float>.zero
    var px = SIMD4<Float>.zero
    var facing = SIMD4<Float>.zero
    var sun = SIMD4<Float>.zero
    var sunColor = SIMD4<Float>.zero
    var moon = SIMD4<Float>.zero
    var moonLight = SIMD4<Float>.zero
    var moonColor = SIMD4<Float>.zero
    var gc = SIMD4<Float>.zero
    var gnp = SIMD4<Float>.zero
    var expo = SIMD4<Float>.zero
    var night = SIMD4<Float>.zero
    var grade0 = SIMD4<Float>.zero
    var grade1 = SIMD4<Float>.zero
    var grade2 = SIMD4<Float>.zero
    var horizon = SIMD4<Float>.zero
    var weather0 = SIMD4<Float>.zero   // low, mid, high cloud, total cover
    var weather1 = SIMD4<Float>.zero   // precipitation 0…1, snow, fog, cloud time (s)
}

struct OVUniforms {
    var view = SIMD4<Float>.zero
    var px = SIMD4<Float>.zero
    var facing = SIMD4<Float>.zero
    var stars = SIMD4<Float>.zero
    var moon = SIMD4<Float>.zero
    var horizon = SIMD4<Float>.zero
    var grade = SIMD4<Float>.zero
    var metA = SIMD4<Float>.zero
    var metP = SIMD4<Float>.zero
    var weather0 = SIMD4<Float>.zero
    var weather1 = SIMD4<Float>.zero
    var sunInfo = SIMD4<Float>.zero    // sun alt, az, sunlit precipitation brightness, 0
}

struct LUTUniforms {
    var p = SIMD4<Float>.zero
}

// MARK: - Theme grading

struct SkyGrade: Equatable {
    var saturation: Double
    var contrast: Double
    var lift: Double
    var exposure: Double
    var mono: Double
    var periwinkle: Double
    var warm: Double
    var tint: SIMD3<Double>

    static func forTheme(_ theme: SkyTheme) -> SkyGrade {
        switch theme {
        case .natural:
            return SkyGrade(saturation: 1.07, contrast: 1.0, lift: 0.0, exposure: 1.0, mono: 0.0,
                            periwinkle: 0.15, warm: 0.08, tint: SIMD3(1, 1, 1))
        case .pastel:
            return SkyGrade(saturation: 1.0, contrast: 0.86, lift: 0.045, exposure: 1.12, mono: 0.0,
                            periwinkle: 0.9, warm: 0.12, tint: SIMD3(1.0, 0.985, 1.02))
        case .vivid:
            return SkyGrade(saturation: 1.30, contrast: 1.06, lift: 0.0, exposure: 1.0, mono: 0.0,
                            periwinkle: 0.10, warm: 0.40, tint: SIMD3(1, 1, 1))
        case .mono:
            return SkyGrade(saturation: 1.0, contrast: 0.95, lift: 0.01, exposure: 0.98, mono: 0.9,
                            periwinkle: 0.0, warm: 0.0, tint: SIMD3(1, 1, 1))
        }
    }

    static func lerp(_ a: SkyGrade, _ b: SkyGrade, _ t: Double) -> SkyGrade {
        func l(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        return SkyGrade(saturation: l(a.saturation, b.saturation), contrast: l(a.contrast, b.contrast),
                        lift: l(a.lift, b.lift), exposure: l(a.exposure, b.exposure), mono: l(a.mono, b.mono),
                        periwinkle: l(a.periwinkle, b.periwinkle), warm: l(a.warm, b.warm),
                        tint: a.tint + (b.tint - a.tint) * t)
    }
}

// MARK: - Small math helpers

@inline(__always) func skyClamp(_ x: Double, _ lo: Double, _ hi: Double) -> Double { min(max(x, lo), hi) }
@inline(__always) func skySmoothstep(_ e0: Double, _ e1: Double, _ x: Double) -> Double {
    let t = skyClamp((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)
}
@inline(__always) func skyWrapPi(_ a: Double) -> Double {
    a - 2 * Double.pi * floor((a + Double.pi) / (2 * Double.pi))
}
@inline(__always) func skyDir(alt: Double, az: Double) -> SIMD3<Double> {
    SIMD3(cos(alt) * sin(az), cos(alt) * cos(az), sin(alt))
}
func skyPiecewise(_ x: Double, _ table: [(Double, Double)]) -> Double {
    // table sorted by descending x
    if x >= table[0].0 { return table[0].1 }
    for i in 1..<table.count where x >= table[i].0 {
        let (x0, y0) = table[i - 1], (x1, y1) = table[i]
        return y1 + (y0 - y1) * (x - x1) / (x0 - x1)
    }
    return table[table.count - 1].1
}

let skyDeg = Double.pi / 180

// MARK: - Visual state

/// Everything that determines the picture, in a form that can be interpolated between updates.
struct SkyVisualState {
    var sunAlt: Double
    var sunAz: Double
    var moonAlt: Double
    var moonAz: Double
    var moonIllum: Double
    var moonDiamDeg: Double
    var gc: SIMD3<Double>
    var gnp: SIMD3<Double>
    var facingAz: Double
    var hemi: Double
    /// Horizontal field of view (degrees of azimuth across the canvas). Widened in summer / at high
    /// latitude so that today's sunrise and sunset azimuths always stay on screen.
    var azSpanDeg: Double
    var grade: SkyGrade
    var sunGlow: Double
    var starBrightness: Double
    var nightDim: Double
    var dayDepth: Double
    var starsOpacity: Double
    var twinkle: Double
    var mwOpacity: Double
    var moonOpacity: Double
    var planetsOpacity: Double
    var constOpacity: Double
    var horizonFrom: HorizonStyle
    var horizonTo: HorizonStyle
    var horizonMix: Double
    var cityLights: Double
    // weather (all 0 when weather is off / unknown)
    var cloudLow = 0.0
    var cloudMid = 0.0
    var cloudHigh = 0.0
    var cloudCover = 0.0
    var precip = 0.0
    var snow = 0.0
    var fog = 0.0
    var cloudTime = 0.0

    init(snapshot s: SkySnapshot, settings: RenderSettings) {
        sunAlt = s.sun.altitude
        sunAz = s.sun.azimuth
        moonAlt = s.moon.position.altitude
        moonAz = s.moon.position.azimuth
        moonIllum = skyClamp(s.moon.illumination, 0, 1)
        moonDiamDeg = s.moon.angularDiameterDeg > 0 ? s.moon.angularDiameterDeg : 0.52
        gc = skyDir(alt: s.galacticCenter.altitude, az: s.galacticCenter.azimuth)
        gnp = skyDir(alt: s.galacticNorthPole.altitude, az: s.galacticNorthPole.azimuth)
        let north = s.location.latitudeDeg >= 0
        facingAz = north ? Double.pi : 0
        hemi = north ? 1 : -1
        azSpanDeg = SkyVisualState.azimuthSpan(snapshot: s, facingAz: north ? Double.pi : 0)
        grade = SkyGrade.forTheme(settings.theme)
        sunGlow = skyClamp(settings.sunGlow, 0, 2)
        starBrightness = skyClamp(settings.starBrightness, 0, 2)
        nightDim = skyClamp(settings.nightDim, 0, 1)
        dayDepth = skyClamp(settings.dayDepth, 0, 1)
        starsOpacity = settings.showStars ? 1 : 0
        twinkle = (settings.twinkle && !settings.lowPower) ? 1 : 0
        mwOpacity = settings.showMilkyWay ? 1 : 0
        moonOpacity = settings.showMoon ? 1 : 0
        planetsOpacity = settings.showPlanets ? 1 : 0
        constOpacity = settings.showConstellations ? 1 : 0
        horizonFrom = settings.horizon
        horizonTo = settings.horizon
        horizonMix = 1
        cityLights = SkyVisualState.cityLightsFactor(date: s.date, timeZoneID: s.location.timeZoneID)
        cloudTime = s.date.timeIntervalSince1970.truncatingRemainder(dividingBy: 1_000_000)
        if settings.showWeather, let w = s.weather {
            cloudLow = skyClamp(w.lowCloud, 0, 1)
            cloudMid = skyClamp(w.midCloud, 0, 1)
            cloudHigh = skyClamp(w.highCloud, 0, 1)
            cloudCover = skyClamp(max(w.cloudCover, max(cloudLow, max(cloudMid, cloudHigh))), 0, 1)
            // logarithmic, 0.05…20 mm/h: drizzle is faint, 1 mm/h is half, a downpour is the densest
            precip = skySmoothstep(-1.3, 1.3, log10(max(w.precipitation, 0.001)))
            snow = w.isSnow ? 1 : 0
            fog = w.fog ? 1 : 0
        }
        if settings.decorClouds {
            // thin, slow high cirrus plus a faint low streak by day; they fade out after dusk
            let k = skySmoothstep(-10, 2, s.sun.altitude * 180 / .pi)
            cloudHigh = max(cloudHigh, 0.55 * k)
            cloudLow = max(cloudLow, 0.06 * k)
            cloudCover = max(cloudCover, 0.55 * k)
        }
    }

    /// 0 → clear, 1 → fully overcast.
    var overcast: Double { skySmoothstep(0.7, 1.0, cloudCover) }

    /// Windows go dark gradually late at night (local time).
    static func cityLightsFactor(date: Date, timeZoneID: String) -> Double {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: timeZoneID) ?? .current
        let c = cal.dateComponents([.hour, .minute], from: date)
        let h = Double(c.hour ?? 20) + Double(c.minute ?? 0) / 60
        if h >= 23 { return 1 - 0.3 * (h - 23) }
        if h < 3 { return 0.7 - 0.12 * h }
        if h < 6 { return 0.34 + 0.08 * (h - 3) }
        return 1
    }

    /// span = clamp(2 · |sunrise azimuth − facing| + 36°, 200°, 330°), from the sun's declination
    /// (derived from its current alt/az, so it is stable through the day).
    static func azimuthSpan(snapshot s: SkySnapshot, facingAz: Double) -> Double {
        let phi = skyClamp(s.location.latitudeDeg, -89.9, 89.9) * skyDeg
        let alt = s.sun.altitude, az = s.sun.azimuth
        let sinDec = sin(phi) * sin(alt) + cos(phi) * cos(alt) * cos(az)
        let c = sinDec / cos(phi)
        guard abs(c) < 1 else { return 330 }                 // polar day / night: widest view
        let riseAz = acos(c)                                  // from north, eastern half
        let offset = abs(skyWrapPi(riseAz - facingAz)) / skyDeg
        let span = skyClamp(2 * offset + 36, 200, 330)
        return (span * 10).rounded() / 10                     // quantised: no cache churn from tiny drifts
    }

    static func lerp(_ a: SkyVisualState, _ b: SkyVisualState, _ t: Double) -> SkyVisualState {
        func l(_ x: Double, _ y: Double) -> Double { x + (y - x) * t }
        func la(_ x: Double, _ y: Double) -> Double { x + skyWrapPi(y - x) * t }
        func lv(_ x: SIMD3<Double>, _ y: SIMD3<Double>) -> SIMD3<Double> {
            let v = x + (y - x) * t
            let n = simd_length(v)
            return n > 1e-9 ? v / n : y
        }
        var r = b
        r.sunAlt = l(a.sunAlt, b.sunAlt); r.sunAz = la(a.sunAz, b.sunAz)
        r.moonAlt = l(a.moonAlt, b.moonAlt); r.moonAz = la(a.moonAz, b.moonAz)
        r.moonIllum = l(a.moonIllum, b.moonIllum); r.moonDiamDeg = l(a.moonDiamDeg, b.moonDiamDeg)
        r.gc = lv(a.gc, b.gc); r.gnp = lv(a.gnp, b.gnp)
        r.azSpanDeg = l(a.azSpanDeg, b.azSpanDeg)
        r.grade = SkyGrade.lerp(a.grade, b.grade, t)
        r.sunGlow = l(a.sunGlow, b.sunGlow); r.starBrightness = l(a.starBrightness, b.starBrightness)
        r.nightDim = l(a.nightDim, b.nightDim); r.dayDepth = l(a.dayDepth, b.dayDepth)
        r.starsOpacity = l(a.starsOpacity, b.starsOpacity); r.twinkle = l(a.twinkle, b.twinkle)
        r.mwOpacity = l(a.mwOpacity, b.mwOpacity); r.moonOpacity = l(a.moonOpacity, b.moonOpacity)
        r.planetsOpacity = l(a.planetsOpacity, b.planetsOpacity); r.constOpacity = l(a.constOpacity, b.constOpacity)
        r.horizonMix = l(a.horizonMix, b.horizonMix)
        r.cityLights = l(a.cityLights, b.cityLights)
        r.cloudLow = l(a.cloudLow, b.cloudLow); r.cloudMid = l(a.cloudMid, b.cloudMid)
        r.cloudHigh = l(a.cloudHigh, b.cloudHigh); r.cloudCover = l(a.cloudCover, b.cloudCover)
        r.precip = l(a.precip, b.precip); r.snow = l(a.snow, b.snow); r.fog = l(a.fog, b.fog)
        return r
    }

    /// True when the change is large enough to be worth a ~1 s animated transition.
    static func isSignificant(from a: SkyVisualState, to b: SkyVisualState) -> Bool {
        let ang = 0.12 * skyDeg
        if abs(a.sunAlt - b.sunAlt) > ang || abs(skyWrapPi(a.sunAz - b.sunAz)) > ang * 3 { return true }
        if abs(a.moonAlt - b.moonAlt) > ang || abs(skyWrapPi(a.moonAz - b.moonAz)) > ang * 3 { return true }
        if abs(a.moonIllum - b.moonIllum) > 0.02 { return true }
        if a.grade != b.grade || a.hemi != b.hemi { return true }
        let scalars: [(Double, Double)] = [(a.sunGlow, b.sunGlow), (a.starBrightness, b.starBrightness),
                                           (a.nightDim, b.nightDim), (a.dayDepth, b.dayDepth), (a.starsOpacity, b.starsOpacity),
                                           (a.twinkle, b.twinkle), (a.mwOpacity, b.mwOpacity),
                                           (a.moonOpacity, b.moonOpacity), (a.planetsOpacity, b.planetsOpacity),
                                           (a.constOpacity, b.constOpacity), (a.horizonMix, b.horizonMix),
                                           (a.cityLights, b.cityLights), (a.cloudLow, b.cloudLow),
                                           (a.cloudMid, b.cloudMid), (a.cloudHigh, b.cloudHigh),
                                           (a.cloudCover, b.cloudCover), (a.precip, b.precip), (a.snow, b.snow),
                                           (a.fog, b.fog)]
        for (x, y) in scalars where abs(x - y) > 0.01 { return true }
        return a.horizonFrom != b.horizonFrom || a.horizonTo != b.horizonTo
    }

    // MARK: derived quantities shared by background + overlay

    var sunAltDeg: Double { sunAlt / skyDeg }
    var moonAltDeg: Double { moonAlt / skyDeg }

    /// 0 in daylight → 1 in full night.
    var nightness: Double { skySmoothstep(-4, -14, sunAltDeg) }

    /// How strongly the moon lights the night sky (0…1).
    var moonSky: Double {
        pow(moonIllum, 1.3) * skySmoothstep(-2, 18, moonAltDeg) * moonOpacity
    }

    static func styleIndex(_ s: HorizonStyle) -> Float {
        switch s {
        case .none: return 0
        case .hills: return 1
        case .mountains: return 2
        case .sea: return 3
        case .city: return 4
        }
    }

    var cityWeight: Double {
        (horizonFrom == .city ? 1 - horizonMix : 0) + (horizonTo == .city ? horizonMix : 0)
    }

    var dominantHorizon: HorizonStyle { horizonMix < 0.5 ? horizonFrom : horizonTo }

    /// Faintest visible star magnitude for the current sky brightness.
    var limitingMagnitude: Double {
        var lm = skyPiecewise(sunAltDeg, [(0, -4.5), (-3, -1.2), (-6, 1.6), (-9, 3.7), (-12, 5.0), (-15, 5.9), (-18, 6.4)])
        lm -= 1.6 * moonSky
        lm -= 0.5 * cityWeight
        lm -= 1.5 * fog + 1.0 * precip
        return lm
    }
}

// MARK: - Atmosphere helpers (CPU)

enum SkyAtmosphere {
    /// Kasten–Young air mass.
    static func airmass(altDeg: Double) -> Double {
        let h = max(altDeg, -0.8)
        return 1 / (sin(h * skyDeg) + 0.50572 * pow(h + 6.07995, -1.6364))
    }

    /// Normalized colour of direct sun/moon light after the atmosphere, and its relative brightness.
    static func directLight(altDeg: Double) -> (color: SIMD3<Double>, brightness: Double) {
        let tau = SIMD3<Double>(0.106, 0.181, 0.307)
        let X = airmass(altDeg: altDeg)
        let T = SIMD3<Double>(exp(-tau.x * X), exp(-tau.y * X), exp(-tau.z * X))
        let m = max(T.x, max(T.y, T.z), 1e-6)
        let n = T / m
        let c = SIMD3<Double>(pow(n.x, 0.62), pow(n.y, 0.62), pow(n.z, 0.62))
        return (c, simd_dot(T, SIMD3(0.2126, 0.7152, 0.0722)))
    }

    /// Scale applied to the LUT so twilight radiances stay in half-float range.
    static func lutScale(altDeg: Double) -> Double {
        exp(min(0.75 * max(0, -altDeg), 16))
    }

    /// Target (post-exposure) sky luminance at the reference direction.
    static func sunKey(altDeg: Double) -> Double {
        skyPiecewise(altDeg, [(30, 0.80), (10, 0.74), (3, 0.56), (0, 0.44), (-3, 0.27), (-6, 0.115),
                              (-9, 0.042), (-12, 0.013), (-15, 0.003), (-18, 0)])
    }
}

// MARK: - Uniform building

struct SkyViewGeometry {
    var canvasRect: CGRect
    var pixelWidth: Double
    var pixelHeight: Double
    var pxScale: Double

    var canvasPx: SIMD2<Double> {
        SIMD2(pixelWidth / Double(max(canvasRect.width, 1e-6)), pixelHeight / Double(max(canvasRect.height, 1e-6)))
    }
    /// Pixels per landscape unit (the canvas width is always 200 units, whatever the azimuth span,
    /// so horizon silhouettes keep their on-screen feature size).
    var pxPerDegX: Double { canvasPx.x / 200 }
    func pxPerAzDeg(_ spanDeg: Double) -> Double { canvasPx.x / spanDeg }
    var pxPerDegY: Double { canvasPx.y / 83 }
}

enum SkyUniformBuilder {
    static func f4(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> SIMD4<Float> {
        SIMD4(Float(a), Float(b), Float(c), Float(d))
    }
    static func f4(_ v: SIMD3<Double>, _ w: Double) -> SIMD4<Float> { f4(v.x, v.y, v.z, w) }

    static func sunDiscRadiusDeg(_ s: SkyVisualState) -> Double {
        0.27 * 2.6 * (1 + 0.30 * skySmoothstep(20, 0, s.sunAltDeg))
    }
    static func moonDiscRadiusDeg(_ s: SkyVisualState) -> Double {
        0.5 * s.moonDiamDeg * 4.4 * (1 + 0.12 * skySmoothstep(20, 0, s.moonAltDeg))
    }

    static func background(_ s: SkyVisualState, _ g: SkyViewGeometry) -> BGUniforms {
        var u = BGUniforms()
        let cr = g.canvasRect
        u.view = f4(Double(cr.minX), Double(cr.minY), Double(cr.width), Double(cr.height))
        u.px = f4(g.pixelWidth, g.pixelHeight, g.pxPerDegX, g.pxPerDegY)
        u.facing = f4(s.facingAz, s.hemi, g.pxScale, s.azSpanDeg)

        let sunL = SkyAtmosphere.directLight(altDeg: s.sunAltDeg)
        let discI = 6.0 + 8.0 * skySmoothstep(-0.5, 3, s.sunAltDeg) + 10.0 * skySmoothstep(3, 25, s.sunAltDeg)
        u.sun = f4(s.sunAlt, s.sunAz, s.sunGlow, sunDiscRadiusDeg(s))
        u.sunColor = f4(sunL.color, discI * (0.35 + 0.65 * min(1, s.sunGlow)) * (1 - 0.9 * s.overcast))

        // moon
        let illum = s.moonIllum
        u.moon = f4(s.moonAlt, s.moonAz, illum, moonDiscRadiusDeg(s))
        let cosI = 2 * illum - 1
        let sinI = sqrt(max(0, 1 - cosI * cosI))
        let limb = moonLimbDirection(s, g)
        u.moonLight = f4(limb.x, limb.y, cosI, sinI)
        let moonL = SkyAtmosphere.directLight(altDeg: s.moonAltDeg)
        let moonBase = SIMD3<Double>(1.0, 0.975, 0.93)
        let mc = moonBase * (SIMD3(1, 1, 1) * 0.35 + moonL.color * 0.65)
        u.moonColor = f4(mc, s.moonOpacity)
        let nightMoon = skySmoothstep(2, -9, s.sunAltDeg)
        let horizonDim = 0.55 + 0.45 * skySmoothstep(0, 12, s.moonAltDeg)
        u.night.w = Float((0.45 + 1.55 * nightMoon) * horizonDim)

        // milky way
        let mw = s.mwOpacity * 0.028 * (1 - 0.7 * s.cityWeight) * (1 - s.overcast) * (1 - 0.8 * s.fog) * skySmoothstep(-13, -18, s.sunAltDeg) * (1 - 0.85 * s.moonSky)
        u.gc = f4(s.gc, mw)
        u.gnp = f4(s.gnp, nightMoon * 0.35 + 0.15)

        // exposure
        let sunScale = SkyAtmosphere.lutScale(altDeg: s.sunAltDeg)
        let moonScale = SkyAtmosphere.lutScale(altDeg: s.moonAltDeg)
        let sunKey = SkyAtmosphere.sunKey(altDeg: s.sunAltDeg)
        let moonKey = 0.020 * pow(illum, 1.4) * skySmoothstep(-4, 12, s.moonAltDeg) * skySmoothstep(-5, -12, s.sunAltDeg) * s.moonOpacity
        u.expo = f4(sunKey, moonKey, 1e-6 * sunScale, 1e-6 * moonScale)

        let nightness = s.nightness
        u.night.x = Float(nightness)
        u.night.y = Float(s.nightDim)
        u.night.z = Float(s.cityLights * skySmoothstep(1, -7, s.sunAltDeg))

        let gr = s.grade
        u.grade0 = f4(gr.saturation, gr.contrast, gr.lift, gr.exposure)
        u.grade1 = f4(gr.tint, gr.mono)
        // high sun: keep bloom modest so desktop icons stay readable
        let glowFactor = 1 - 0.35 * skySmoothstep(25, 60, s.sunAltDeg)
        let twilight = 0.22 * skySmoothstep(9, 1, s.sunAltDeg) * skySmoothstep(-13, -4, s.sunAltDeg) * (1 - gr.mono)
        u.grade2 = f4(gr.periwinkle, gr.warm, glowFactor, twilight)
        // deep daytime blue: full strength once the sun is ~10° up, gone by sunset so dusk keeps its colours
        let depth = s.dayDepth * skySmoothstep(-1, 10, s.sunAltDeg)
        u.horizon = SIMD4(styleIndex(s.horizonFrom), styleIndex(s.horizonTo), Float(s.horizonMix), Float(depth))
        u.weather0 = f4(s.cloudLow, s.cloudMid, s.cloudHigh, s.cloudCover)
        u.weather1 = f4(s.precip, s.snow, s.fog, s.cloudTime)
        return u
    }

    static func styleIndex(_ h: HorizonStyle) -> Float { SkyVisualState.styleIndex(h) }

    /// Screen-space direction (unit, y up) from the moon's centre toward its bright limb.
    static func moonLimbDirection(_ s: SkyVisualState, _ g: SkyViewGeometry) -> SIMD2<Double> {
        let m = skyDir(alt: s.moonAlt, az: s.moonAz)
        let sun = skyDir(alt: s.sunAlt, az: s.sunAz)
        var t = sun - simd_dot(sun, m) * m
        let tl = simd_length(t)
        if tl < 1e-6 { return SIMD2(0, 1) }
        t /= tl
        let eAz = SIMD3<Double>(cos(s.moonAz), -sin(s.moonAz), 0)
        let eAlt = SIMD3<Double>(-sin(s.moonAlt) * sin(s.moonAz), -sin(s.moonAlt) * cos(s.moonAz), cos(s.moonAlt))
        let dx = simd_dot(t, eAz) / max(cos(s.moonAlt), 0.05) * g.pxPerAzDeg(s.azSpanDeg)
        let dy = simd_dot(t, eAlt) * g.pxPerDegY
        let v = SIMD2<Double>(dx, dy)
        let n = simd_length(v)
        return n > 1e-9 ? v / n : SIMD2(0, 1)
    }

    static func canvasPoint(alt: Double, az: Double, facing: Double, spanDeg: Double) -> SIMD2<Double> {
        SIMD2(0.5 + skyWrapPi(az - facing) / (spanDeg * skyDeg), (alt / skyDeg + 8) / 83)
    }

    static func overlay(_ s: SkyVisualState, _ g: SkyViewGeometry, time: Double, starInterp: Double) -> OVUniforms {
        var u = OVUniforms()
        let cr = g.canvasRect
        u.view = f4(Double(cr.minX), Double(cr.minY), Double(cr.width), Double(cr.height))
        u.px = f4(g.pixelWidth, g.pixelHeight, g.pxPerDegX, g.pxPerDegY)
        u.facing = f4(s.facingAz, s.hemi, g.pxScale, time)
        let nightDimF = 1 - 0.45 * s.nightDim * s.nightness
        let dayFade = skySmoothstep(-0.5, -5.0, s.sunAltDeg)
        let cloudDim = 1 - 0.95 * s.overcast
        u.stars = f4(s.limitingMagnitude, s.starBrightness * s.starsOpacity * nightDimF * dayFade * cloudDim, s.twinkle, starInterp)
        let mc = canvasPoint(alt: s.moonAlt, az: s.moonAz, facing: s.facingAz, spanDeg: s.azSpanDeg)
        let moonR = s.moonOpacity > 0.01 && s.moonAltDeg > -2 ? moonDiscRadiusDeg(s) : 0
        u.moon = f4(mc.x, mc.y, moonR, s.planetsOpacity)
        u.horizon = SIMD4(styleIndex(s.horizonFrom), styleIndex(s.horizonTo), Float(s.horizonMix),
                          Float(s.constOpacity * 0.32 * skySmoothstep(-7, -14, s.sunAltDeg) * (1 - 0.4 * s.moonSky) * nightDimF
                                * (1 - 0.8 * s.cloudCover)))
        u.grade = f4(s.grade.saturation, s.grade.mono, s.starBrightness * nightDimF * dayFade, 0)
        u.weather0 = f4(s.cloudLow, s.cloudMid, s.cloudHigh, s.cloudCover)
        u.weather1 = f4(s.precip, s.snow, s.fog, s.cloudTime)
        let precipLight = 0.25 + 0.75 * skySmoothstep(-10, 5, s.sunAltDeg)
        u.sunInfo = f4(s.sunAlt, s.sunAz, precipLight * (1 - 0.4 * s.nightDim * s.nightness), s.azSpanDeg)
        return u
    }
}
