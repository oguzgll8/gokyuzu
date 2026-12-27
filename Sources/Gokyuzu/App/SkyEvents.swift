// Gökyüzü — upcoming sky events (full/new moon, meteor showers, equinoxes and solstices), computed offline.

import Foundation
import simd

struct SkyEvent: Identifiable, Equatable {
    var id: String
    var date: Date
    var title: String
    var symbol: String      // SF Symbol
}

enum SkyEvents {
    /// Events from `date` on, soonest first. A meteor shower is dated to its best dark hour at `location`.
    static func upcoming(from date: Date, location: GeoLocation, limit: Int = 3) -> [SkyEvent] {
        guard limit > 0 else { return [] }
        var events: [SkyEvent] = []
        func add(_ kind: String, _ d: Date, _ title: String, _ symbol: String) {
            events.append(SkyEvent(id: "\(kind)-\(Int(d.timeIntervalSince1970 / 86400))", date: d, title: title, symbol: symbol))
        }
        for (angle, kind, title, symbol) in [(0.0, "new-moon", L("Yeni ay", "New moon"), "moonphase.new.moon"),
                                             (180.0, "full-moon", L("Dolunay", "Full moon"), "moonphase.full.moon")] {
            var from = date
            for _ in 0..<limit {
                let d = next(angle, degreesPerDay: 12.1907, after: from, angleAt: moonElongationDeg)
                add(kind, d, title, symbol)
                from = d.addingTimeInterval(86400)
            }
        }
        for season in 0..<4 {
            let d = next(Double(season) * 90, degreesPerDay: 0.98565, after: date, angleAt: sunLongitudeDeg)
            let (title, symbol) = seasonText(season, south: location.latitudeDeg < 0)
            add("season", d, title, symbol)
        }
        for shower in showers {
            guard let d = nextBestHour(shower, from: date, location: location) else { continue }
            add(shower.name, d, L("\(shower.name) meteor yağmuru, saatte en çok ~\(shower.zhr)",
                                  "\(shower.name) meteor shower, up to ~\(shower.zhr) an hour"), "sparkles")
        }
        return Array(events.sorted { $0.date < $1.date }.prefix(limit))
    }

    /// Shooting star frequency for this moment (1 = ordinary night). Rises only around a shower's peak and
    /// while its radiant is up. The ordinary sky draws about 30 an hour, so showers are scaled against that.
    static func meteorRate(at date: Date, location: GeoLocation) -> Double {
        let sun = sunLongitudeJ2000Deg(date)
        var rate = 1.0
        for s in showers {
            let a = activity(s, sunDeg: sun)
            if a > 0 { rate += a * Double(s.zhr) / 30 * max(0, sin(radiantAltitude(s, date: date, location: location))) }
        }
        return rate
    }

    // MARK: Moon and seasons

    private static func seasonText(_ season: Int, south: Bool) -> (String, String) {
        switch (season + (south ? 2 : 0)) % 4 {
        case 0: return (L("İlkbahar ekinoksu", "Spring equinox"), "sun.and.horizon")
        case 1: return (L("Yaz gündönümü", "Summer solstice"), "sun.max")
        case 2: return (L("Sonbahar ekinoksu", "Autumn equinox"), "sun.and.horizon")
        default: return (L("Kış gündönümü", "Winter solstice"), "snowflake")
        }
    }

    private static func centuries(_ date: Date) -> Double { Astronomy.centuriesTT(jdUT: Astronomy.julianDay(date)) }

    private static func sunLongitudeDeg(_ date: Date) -> Double {
        Astronomy.sunEcliptic(t: centuries(date)).lambda / Astronomy.deg
    }

    private static func moonElongationDeg(_ date: Date) -> Double {
        let t = centuries(date)
        return (Astronomy.moonEcliptic(t: t).lambda - Astronomy.sunEcliptic(t: t).lambda) / Astronomy.deg
    }

    /// First moment after `date` when a steadily growing angle reaches `target` degrees.
    private static func next(_ target: Double, degreesPerDay rate: Double, after date: Date,
                             angleAt: (Date) -> Double) -> Date {
        var ahead = Astronomy.norm360(target - angleAt(date))
        while true {
            var d = date.addingTimeInterval(ahead / rate * 86400)
            for _ in 0..<8 {
                d.addTimeInterval(Astronomy.wrap180(target - angleAt(d)) / rate * 86400)
            }
            if d >= date { return d }
            ahead += 360    // the event had just passed
        }
    }

    // MARK: Meteor showers

    /// Peak (solar longitude, J2000), radiant and hourly rate: IMO Meteor Shower Calendar 2027, table 5.
    private struct Shower {
        let name: String
        let peakSunDeg: Double
        let raDeg: Double, decDeg: Double
        let zhr: Int
        let halfWidthDeg: Double    // solar longitude from the peak to half activity (approximate)
    }

    private static let showers = [
        Shower(name: "Quadrantid", peakSunDeg: 283.15, raDeg: 230, decDeg: 49, zhr: 80, halfWidthDeg: 0.3),
        Shower(name: "Lyrid", peakSunDeg: 32.32, raDeg: 271, decDeg: 34, zhr: 18, halfWidthDeg: 0.7),
        Shower(name: "Eta Aquariid", peakSunDeg: 45.5, raDeg: 338, decDeg: -1, zhr: 50, halfWidthDeg: 2.5),
        Shower(name: "Perseid", peakSunDeg: 140.0, raDeg: 48, decDeg: 58, zhr: 100, halfWidthDeg: 1.0),
        Shower(name: "Orionid", peakSunDeg: 208, raDeg: 95, decDeg: 16, zhr: 20, halfWidthDeg: 2.0),
        Shower(name: "Leonid", peakSunDeg: 235.27, raDeg: 152, decDeg: 22, zhr: 15, halfWidthDeg: 0.7),
        Shower(name: "Geminid", peakSunDeg: 262.2, raDeg: 112, decDeg: 33, zhr: 150, halfWidthDeg: 0.8),
        Shower(name: "Ursid", peakSunDeg: 270.7, raDeg: 217, decDeg: 76, zhr: 10, halfWidthDeg: 0.5),
    ]

    /// Shower tables use the J2000 equinox; the Sun code gives the equinox of date.
    private static func sunLongitudeJ2000Deg(_ date: Date) -> Double {
        sunLongitudeDeg(date) - 1.39697 * centuries(date)
    }

    /// 1 at the peak, 0.5 at the half width, fading smoothly to exactly 0 at three half widths.
    private static func activity(_ s: Shower, sunDeg: Double) -> Double {
        let x = abs(Astronomy.wrap180(sunDeg - s.peakSunDeg)) / s.halfWidthDeg
        return x < 3 ? pow(cos(x / 3 * .pi / 2), 4.8) : 0
    }

    private static func radiantAltitude(_ s: Shower, date: Date, location: GeoLocation) -> Double {
        let jd = Astronomy.julianDay(date)
        let frame = Astronomy.LocalFrame(jdUT: jd, t: Astronomy.centuriesTT(jdUT: jd), location: location)
        return asin(Astronomy.clamp((frame.fromJ2000 * Astronomy.unitVector(raDeg: s.raDeg, decDeg: s.decDeg)).z))
    }

    /// The next peak's best dark hour, or nil when the radiant stays too low there (or the night too bright).
    private static func nextBestHour(_ s: Shower, from date: Date, location: GeoLocation) -> Date? {
        var from = date.addingTimeInterval(-86400)
        for _ in 0..<2 {
            let peak = next(s.peakSunDeg, degreesPerDay: 0.98565, after: from, angleAt: sunLongitudeJ2000Deg)
            if let best = bestHour(s, peak: peak, location: location), best >= date { return best }
            from = peak.addingTimeInterval(86400)
        }
        return nil
    }

    private static func bestHour(_ s: Shower, peak: Date, location: GeoLocation) -> Date? {
        var best: (date: Date, score: Double)?
        for step in -24...24 {
            let d = peak.addingTimeInterval(Double(step) * 1800)
            guard Astronomy.sunAltitudeDeg(date: d, location: location) < -12 else { continue }
            let alt = radiantAltitude(s, date: d, location: location)
            guard alt > 10 * Astronomy.deg else { continue }
            let score = sin(alt) * activity(s, sunDeg: sunLongitudeJ2000Deg(d))
            if score > best?.score ?? 0 { best = (d, score) }
        }
        return best?.date
    }
}
