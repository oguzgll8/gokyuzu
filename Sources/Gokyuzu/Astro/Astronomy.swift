// Gökyüzü — astronomy engine (public API, time, frames, Sun, refraction).
//
// Methods: Meeus, "Astronomical Algorithms" (2nd ed.) — GMST (12.4), low-precision Sun (ch. 25),
// precession (21.2–21.4), Moon (ch. 47–48, truncated). Planets: JPL approximate Keplerian elements
// (E. M. Standish, valid 1800–2050). Refraction: Sæmundsson's inverse of Bennett's formula.
//
// Altitudes in SkySnapshot are apparent (refracted) for objects above ~-2°. DayPhase, SunTimes and
// sunAltitudeDeg use the geometric (unrefracted) Sun altitude, as the standard thresholds
// (-0.833°, -6°, -12°, -18°) already include refraction.

import Foundation
import simd

public enum Astronomy {

    // MARK: Public API

    public static func snapshot(date: Date, location: GeoLocation) -> SkySnapshot {
        let jd = julianDay(date)
        let t = centuriesTT(jdUT: jd)
        let frame = LocalFrame(jdUT: jd, t: t, location: location)

        // Sun
        let sunEc = sunEcliptic(t: t)
        let sunENU = frame.toENU * eclipticToEquatorial(sunEc.vector, obliquity: sunEc.obliquity)
        let sunGeomAltDeg = asin(clamp(sunENU.z)) / deg
        let sun = horizontal(sunENU, refract: true)
        let ha = wrap180(frame.lstDeg - equatorialRADec(sunEc).0)   // < 0 before solar noon

        // Moon (topocentric)
        let moon = moonInfo(t: t, frame: frame, sun: sunEc)

        // Planets
        let planets = planetInfos(t: t, frame: frame)

        // Stars: one rotation matrix (precession J2000 → date, then equatorial → local ENU)
        let cat = catalog
        let m = frame.fromJ2000
        var stars = [StarPoint]()
        stars.reserveCapacity(cat.vectors.count)
        for i in 0..<cat.vectors.count {
            let u = m * cat.vectors[i]
            stars.append(StarPoint(position: horizontal(u, refract: true), magnitude: cat.mags[i], bv: cat.bvs[i]))
        }

        let gc = horizontal(m * unitVector(raDeg: 266.405, decDeg: -28.936), refract: false)
        let gnp = horizontal(m * unitVector(raDeg: 192.859, decDeg: 27.128), refract: false)

        return SkySnapshot(date: date, location: location, sun: sun, phase: dayPhase(sunAltitudeDeg: sunGeomAltDeg),
                           isMorning: ha < 0, moon: moon, planets: planets, stars: stars,
                           constellationLines: cat.lines, galacticCenter: gc, galacticNorthPole: gnp)
    }

    /// Geometric (unrefracted) altitude of the Sun's centre, degrees.
    public static func sunAltitudeDeg(date: Date, location: GeoLocation) -> Double {
        let jd = julianDay(date)
        let t = centuriesTT(jdUT: jd)
        let sunEc = sunEcliptic(t: t)
        let (ra, dec) = equatorialRADec(sunEc)
        let h = (gmstDeg(jdUT: jd) + location.longitudeDeg - ra) * deg
        let phi = location.latitudeDeg * deg
        return asin(clamp(sin(phi) * sin(dec * deg) + cos(phi) * cos(dec * deg) * cos(h))) / deg
    }

    /// Events of the solar day whose transit falls in the local calendar day of `day` (location.timeZoneID).
    /// Twilight events near midnight may therefore fall just outside that calendar day.
    public static func sunTimes(on day: Date, location: GeoLocation) -> SunTimes {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: location.timeZoneID) ?? TimeZone(secondsFromGMT: 0) ?? cal.timeZone
        let start = cal.startOfDay(for: day)
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
        let mid = start.addingTimeInterval(end.timeIntervalSince(start) / 2)

        // Solar transit nearest the middle of the local day.
        var noon = mid
        for _ in 0..<4 {
            let h = sunHourAngleDeg(date: noon, location: location)
            noon = noon.addingTimeInterval(-h / 360.0 * 86400)
        }

        func event(_ altDeg: Double, rising: Bool) -> Date? {
            let phi = location.latitudeDeg * deg
            var t = noon
            for _ in 0..<5 {
                let (_, dec) = equatorialRADec(sunEcliptic(t: centuriesTT(jdUT: julianDay(t))))
                let c = (sin(altDeg * deg) - sin(phi) * sin(dec * deg)) / (cos(phi) * cos(dec * deg))
                if !(c >= -1 && c <= 1) { return nil }
                let h0 = acos(c) / deg
                let target = rising ? -h0 : h0
                let diff = wrap180(target - sunHourAngleDeg(date: t, location: location))
                t = t.addingTimeInterval(diff / 360.0 * 86400)
                if abs(diff) < 0.001 { break }
            }
            return t
        }

        return SunTimes(astronomicalDawn: event(-18, rising: true), nauticalDawn: event(-12, rising: true),
                        civilDawn: event(-6, rising: true), sunrise: event(-0.833, rising: true),
                        goldenHourMorningEnd: event(6, rising: true), solarNoon: noon,
                        goldenHourEveningStart: event(6, rising: false), sunset: event(-0.833, rising: false),
                        civilDusk: event(-6, rising: false), nauticalDusk: event(-12, rising: false),
                        astronomicalDusk: event(-18, rising: false))
    }

    // MARK: Time & frames

    static let deg = Double.pi / 180
    /// ΔT = TT − UT, seconds (≈ 69 s in the 2020s).
    static let deltaTSeconds = 69.2

    static func julianDay(_ date: Date) -> Double { date.timeIntervalSince1970 / 86400 + 2440587.5 }

    /// Julian centuries of TT since J2000.0.
    static func centuriesTT(jdUT: Double) -> Double { (jdUT + deltaTSeconds / 86400 - 2451545.0) / 36525 }

    /// Greenwich mean sidereal time, degrees (Meeus 12.4).
    static func gmstDeg(jdUT: Double) -> Double {
        let d = jdUT - 2451545.0
        let t = d / 36525
        return norm360(280.46061837 + 360.98564736629 * d + 0.000387933 * t * t - t * t * t / 38710000)
    }

    struct LocalFrame {
        let lstDeg: Double
        /// Equatorial (mean equinox of date) → local East/North/Up.
        let toENU: simd_double3x3
        /// Equatorial J2000 → local East/North/Up (precession folded in).
        let fromJ2000: simd_double3x3

        init(jdUT: Double, t: Double, location: GeoLocation) {
            lstDeg = norm360(gmstDeg(jdUT: jdUT) + location.longitudeDeg)
            let l = lstDeg * deg, p = location.latitudeDeg * deg
            let sl = sin(l), cl = cos(l), sp = sin(p), cp = cos(p)
            toENU = simd_double3x3(rows: [
                SIMD3(-sl, cl, 0),
                SIMD3(-cl * sp, -sl * sp, cp),
                SIMD3(cl * cp, sl * cp, sp)
            ])
            fromJ2000 = toENU * precessionMatrix(t: t)
        }
    }

    /// Rigorous precession matrix J2000 → mean equinox of date (Meeus 21.2–21.4).
    static func precessionMatrix(t: Double) -> simd_double3x3 {
        let as2r = deg / 3600
        let zeta = (2306.2181 * t + 0.30188 * t * t + 0.017998 * t * t * t) * as2r
        let z = (2306.2181 * t + 1.09468 * t * t + 0.018203 * t * t * t) * as2r
        let th = (2004.3109 * t - 0.42665 * t * t - 0.041833 * t * t * t) * as2r
        let cz = cos(zeta), sz = sin(zeta), cZ = cos(z), sZ = sin(z), ct = cos(th), st = sin(th)
        return simd_double3x3(rows: [
            SIMD3(cz * ct * cZ - sz * sZ, -sz * ct * cZ - cz * sZ, -st * cZ),
            SIMD3(cz * ct * sZ + sz * cZ, -sz * ct * sZ + cz * cZ, -st * sZ),
            SIMD3(cz * st, -sz * st, ct)
        ])
    }

    static func unitVector(raDeg: Double, decDeg: Double) -> SIMD3<Double> {
        let a = raDeg * deg, d = decDeg * deg
        return SIMD3(cos(d) * cos(a), cos(d) * sin(a), sin(d))
    }

    static func eclipticToEquatorial(_ v: SIMD3<Double>, obliquity e: Double) -> SIMD3<Double> {
        let ce = cos(e), se = sin(e)
        return SIMD3(v.x, v.y * ce - v.z * se, v.y * se + v.z * ce)
    }

    /// ENU vector (any length) → horizontal coordinates; optional refraction.
    static func horizontal(_ v: SIMD3<Double>, refract: Bool) -> HorizontalCoord {
        let len = simd_length(v)
        var alt = asin(clamp(v.z / len))
        if refract { alt += refractionDeg(trueAltitudeDeg: alt / deg) * deg }
        var az = atan2(v.x, v.y)
        if az < 0 { az += 2 * .pi }
        return HorizontalCoord(altitude: alt, azimuth: az)
    }

    /// Refraction for a true altitude (Sæmundsson / Bennett form), degrees. Fades to 0 between -1° and -2°.
    static func refractionDeg(trueAltitudeDeg h: Double) -> Double {
        if h < -2 { return 0 }
        let hh = max(h, -1)
        var r = 1.02 / tan((hh + 10.3 / (hh + 5.11)) * deg) / 60
        if h < -1 { r *= (h + 2) }
        return max(0, r)
    }

    static func dayPhase(sunAltitudeDeg a: Double) -> DayPhase {
        if a < -18 { return .night }
        if a < -12 { return .astronomicalTwilight }
        if a < -6 { return .nauticalTwilight }
        if a < -0.833 { return .civilTwilight }
        if a < 6 { return .goldenHour }
        return .day
    }

    // MARK: Sun (Meeus ch. 25, apparent, mean equinox of date)

    struct SunEcliptic {
        var lambda: Double      // apparent ecliptic longitude, radians
        var distanceAU: Double
        var obliquity: Double   // true obliquity, radians
        var vector: SIMD3<Double> { SIMD3(cos(lambda), sin(lambda), 0) }
    }

    static func sunEcliptic(t: Double) -> SunEcliptic {
        let l0 = 280.46646 + 36000.76983 * t + 0.0003032 * t * t
        let m = (357.52911 + 35999.05029 * t - 0.0001537 * t * t) * deg
        let e = 0.016708634 - 0.000042037 * t - 0.0000001267 * t * t
        let c = (1.914602 - 0.004817 * t - 0.000014 * t * t) * sin(m)
            + (0.019993 - 0.000101 * t) * sin(2 * m) + 0.000289 * sin(3 * m)
        let nu = m + c * deg
        let r = 1.000001018 * (1 - e * e) / (1 + e * cos(nu))
        let omega = (125.04 - 1934.136 * t) * deg
        let lambda = (l0 + c - 0.00569 - 0.00478 * sin(omega)) * deg
        let eps = (meanObliquityDeg(t: t) + 0.00256 * cos(omega)) * deg
        return SunEcliptic(lambda: lambda, distanceAU: r, obliquity: eps)
    }

    static func meanObliquityDeg(t: Double) -> Double {
        23.0 + (26.0 + (21.448 - 46.8150 * t - 0.00059 * t * t + 0.001813 * t * t * t) / 60) / 60
    }

    /// Apparent RA/Dec of the Sun in degrees.
    static func equatorialRADec(_ s: SunEcliptic) -> (Double, Double) {
        let v = eclipticToEquatorial(s.vector, obliquity: s.obliquity)
        return (norm360(atan2(v.y, v.x) / deg), asin(clamp(v.z)) / deg)
    }

    static func sunHourAngleDeg(date: Date, location: GeoLocation) -> Double {
        let jd = julianDay(date)
        let (ra, _) = equatorialRADec(sunEcliptic(t: centuriesTT(jdUT: jd)))
        return wrap180(gmstDeg(jdUT: jd) + location.longitudeDeg - ra)
    }

    // MARK: Small math helpers

    static func clamp(_ x: Double) -> Double { min(1, max(-1, x)) }
    static func norm360(_ x: Double) -> Double { let r = x.truncatingRemainder(dividingBy: 360); return r < 0 ? r + 360 : r }
    static func wrap180(_ x: Double) -> Double { let r = norm360(x); return r >= 180 ? r - 360 : r }
}
