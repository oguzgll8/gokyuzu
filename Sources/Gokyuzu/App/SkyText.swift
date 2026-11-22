// Gökyüzü — Turkish names, symbols and formatting.

import Foundation

enum SkyText {
    /// Friendly phase name shown to the user.
    static func phaseName(_ phase: DayPhase, isMorning: Bool, sunAltitudeDeg alt: Double) -> String {
        switch phase {
        case .night: return "Gece"
        case .astronomicalTwilight, .nauticalTwilight: return isMorning ? "Şafak" : "Alacakaranlık"
        case .civilTwilight: return "Mavi saat"
        case .goldenHour:
            if alt < 1.5 { return isMorning ? "Gün doğumu" : "Gün batımı" }
            return "Altın saat"
        case .day: return "Gündüz"
        }
    }

    /// SF Symbol for the menu bar and header.
    static func phaseSymbol(_ phase: DayPhase, isMorning: Bool) -> String {
        switch phase {
        case .night: return "moon.stars.fill"
        case .astronomicalTwilight, .nauticalTwilight: return "moon.fill"
        case .civilTwilight: return "sun.horizon.fill"
        case .goldenHour: return isMorning ? "sunrise.fill" : "sunset.fill"
        case .day: return "sun.max.fill"
        }
    }

    // MARK: Moon

    static func moonPhaseName(_ phase: Double) -> String {
        moonPhaseEntry(phase).name
    }

    static func moonPhaseSymbol(_ phase: Double) -> String {
        moonPhaseEntry(phase).symbol
    }

    private static func moonPhaseEntry(_ phase: Double) -> (name: String, symbol: String) {
        let p = phase - floor(phase)
        switch p {
        case ..<0.0339, 0.9661...: return ("Yeni ay", "moonphase.new.moon")
        case ..<0.2161: return ("Büyüyen hilal", "moonphase.waxing.crescent")
        case ..<0.2839: return ("İlk dördün", "moonphase.first.quarter")
        case ..<0.4661: return ("Büyüyen ay", "moonphase.waxing.gibbous")
        case ..<0.5339: return ("Dolunay", "moonphase.full.moon")
        case ..<0.7161: return ("Küçülen ay", "moonphase.waning.gibbous")
        case ..<0.7839: return ("Son dördün", "moonphase.last.quarter")
        default: return ("Küçülen hilal", "moonphase.waning.crescent")
        }
    }

    // MARK: Durations / times

    /// "1 sa 12 dk", "12 dk", "1 dk'dan az"
    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int((max(0, seconds) / 60).rounded(.down))
        if total < 1 { return "1 dk’dan az" }
        let h = total / 60, m = total % 60
        if h == 0 { return "\(m) dk" }
        if m == 0 { return "\(h) sa" }
        return "\(h) sa \(m) dk"
    }

    private static var formatterCache: [String: DateFormatter] = [:]

    static func formatter(_ format: String, tz: TimeZone) -> DateFormatter {
        let key = format + "|" + tz.identifier
        if let f = formatterCache[key] { return f }
        let f = DateFormatter()
        f.locale = Locale(identifier: "tr_TR")
        f.timeZone = tz
        f.setLocalizedDateFormatFromTemplate(format)
        formatterCache[key] = f
        return f
    }

    static func time(_ date: Date, tz: TimeZone) -> String {
        formatter("HHmm", tz: tz).string(from: date)
    }

    static func dayTitle(_ date: Date, tz: TimeZone) -> String {
        formatter("dMMMMEEEE", tz: tz).string(from: date)
    }
}

extension GeoLocation {
    var timeZone: TimeZone { TimeZone(identifier: timeZoneID) ?? .current }
}

/// Everything the timeline needs for one local calendar day.
struct DayInfo {
    let key: String
    let start: Date
    let end: Date
    let samples: [Double]          // sun altitude (deg), evenly spaced over start…end (inclusive)
    let times: SunTimes
    let nextDayTimes: SunTimes
    let timeZone: TimeZone

    static let sampleCount = 145   // every 10 minutes

    static func key(for date: Date, location: GeoLocation) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = location.timeZone
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return "\(c.year ?? 0)-\(c.month ?? 0)-\(c.day ?? 0)|\(location.latitudeDeg),\(location.longitudeDeg)|\(location.timeZoneID)"
    }

    init(date: Date, location: GeoLocation) {
        let tz = location.timeZone
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let start = cal.startOfDay(for: date)
        let end = cal.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
        self.key = DayInfo.key(for: date, location: location)
        self.start = start
        self.end = end
        self.timeZone = tz
        let span = end.timeIntervalSince(start)
        self.samples = (0..<DayInfo.sampleCount).map { i in
            let t = start.addingTimeInterval(span * Double(i) / Double(DayInfo.sampleCount - 1))
            return Astronomy.sunAltitudeDeg(date: t, location: location)
        }
        self.times = Astronomy.sunTimes(on: start.addingTimeInterval(span / 2), location: location)
        self.nextDayTimes = Astronomy.sunTimes(on: end.addingTimeInterval(span / 2), location: location)
    }

    var length: TimeInterval { end.timeIntervalSince(start) }

    func fraction(of date: Date) -> Double {
        min(1, max(0, date.timeIntervalSince(start) / length))
    }

    func date(atFraction f: Double) -> Date {
        start.addingTimeInterval(length * min(1, max(0, f)))
    }

    /// Daylight duration, or nil for polar day/night.
    var dayLength: TimeInterval? {
        guard let rise = times.sunrise, let set = times.sunset, set > rise else { return nil }
        return set.timeIntervalSince(rise)
    }

    var isPolarDay: Bool { times.sunrise == nil && times.sunset == nil && (samples.min() ?? 0) > -0.833 }
    var isPolarNight: Bool { times.sunrise == nil && times.sunset == nil && (samples.max() ?? 0) < -0.833 }

    /// "Gün batımına 1 sa 12 dk" style text for the next sunrise / sunset after `date`.
    func nextEventText(after date: Date) -> String {
        var events: [(Date, String)] = []
        for t in [times, nextDayTimes] {
            if let d = t.sunrise { events.append((d, "Gün doğumuna")) }
            if let d = t.goldenHourEveningStart { events.append((d, "Altın saate")) }
            if let d = t.sunset { events.append((d, "Gün batımına")) }
        }
        if let next = events.filter({ $0.0 > date }).min(by: { $0.0 < $1.0 }) {
            return "\(next.1) \(SkyText.duration(next.0.timeIntervalSince(date)))"
        }
        if isPolarDay { return "Kutup gündüzü" }
        if isPolarNight { return "Kutup gecesi" }
        return "—"
    }
}
