// Realsky — names, symbols and formatting in both languages.

import Foundation

enum SkyText {
    /// Friendly phase name shown to the user.
    static func phaseName(_ phase: DayPhase, isMorning: Bool, sunAltitudeDeg alt: Double) -> String {
        switch phase {
        case .night: return L("Gece", "Night")
        case .astronomicalTwilight, .nauticalTwilight: return isMorning ? L("Şafak", "Dawn") : L("Alacakaranlık", "Dusk")
        case .civilTwilight: return L("Mavi saat", "Blue hour")
        case .goldenHour:
            if alt < 1.5 { return isMorning ? L("Gün doğumu", "Sunrise") : L("Gün batımı", "Sunset") }
            return L("Altın saat", "Golden hour")
        case .day: return L("Gündüz", "Daytime")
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
        case ..<0.0339, 0.9661...: return (L("Yeni ay", "New moon"), "moonphase.new.moon")
        case ..<0.2161: return (L("Büyüyen hilal", "Waxing crescent"), "moonphase.waxing.crescent")
        case ..<0.2839: return (L("İlk dördün", "First quarter"), "moonphase.first.quarter")
        case ..<0.4661: return (L("Büyüyen ay", "Waxing gibbous"), "moonphase.waxing.gibbous")
        case ..<0.5339: return (L("Dolunay", "Full moon"), "moonphase.full.moon")
        case ..<0.7161: return (L("Küçülen ay", "Waning gibbous"), "moonphase.waning.gibbous")
        case ..<0.7839: return (L("Son dördün", "Last quarter"), "moonphase.last.quarter")
        default: return (L("Küçülen hilal", "Waning crescent"), "moonphase.waning.crescent")
        }
    }

    // MARK: Durations / times

    /// "1 sa 12 dk", "12 dk", "1 dk'dan az"
    static func duration(_ seconds: TimeInterval) -> String {
        let total = Int((max(0, seconds) / 60).rounded(.down))
        if total < 1 { return L("1 dk’dan az", "under 1 min") }
        let h = total / 60, m = total % 60
        if h == 0 { return L("\(m) dk", "\(m) min") }
        if m == 0 { return L("\(h) sa", "\(h) h") }
        return L("\(h) sa \(m) dk", "\(h) h \(m) min")
    }

    /// 0.8 → "%80" / "80%"
    static func percent(_ value: Double) -> String {
        let n = Int((value * 100).rounded())
        return L("%\(n)", "\(n)%")
    }

    private static var formatterCache: [String: DateFormatter] = [:]

    static func formatter(_ format: String, tz: TimeZone) -> DateFormatter {
        let key = "\(format)|\(tz.identifier)|\(Lang.isTurkish)"
        if let f = formatterCache[key] { return f }
        let f = DateFormatter()
        f.locale = Lang.locale
        f.timeZone = tz
        f.setLocalizedDateFormatFromTemplate(format)
        formatterCache[key] = f
        return f
    }

    static func time(_ date: Date, tz: TimeZone) -> String {
        formatter("jmm", tz: tz).string(from: date)
    }

    static func dayTitle(_ date: Date, tz: TimeZone) -> String {
        formatter("dMMMMEEE", tz: tz).string(from: date)
    }
}

extension GeoLocation {
    var timeZone: TimeZone { TimeZone(identifier: timeZoneID) ?? .current }

    /// The built-in default is stored with its Turkish name.
    var displayName: String { name == GeoLocation.istanbul.name ? L("İstanbul", "Istanbul") : name }
}

/// Everything the timeline needs for one local calendar day.
struct DayInfo {
    let key: String
    let start: Date
    let end: Date
    let samples: [Double]          // sun altitude (deg), evenly spaced over start…end (inclusive)
    let times: SunTimes
    let nextDayTimes: SunTimes
    let previousDayTimes: SunTimes // far north the sun can set after midnight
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
        self.previousDayTimes = Astronomy.sunTimes(on: start.addingTimeInterval(-span / 2), location: location)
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

    /// Next sunrise / golden hour / sunset after `date`: ("Gün batımına", "1 sa 12 dk").
    func nextEvent(after date: Date) -> (title: String, value: String) {
        var events: [(Date, String)] = []
        for t in [previousDayTimes, times, nextDayTimes] {
            if let d = t.sunrise { events.append((d, L("Gün doğumuna", "Sunrise in"))) }
            if let d = t.goldenHourEveningStart { events.append((d, L("Altın saate", "Golden hour in"))) }
            if let d = t.sunset { events.append((d, L("Gün batımına", "Sunset in"))) }
        }
        if let next = events.filter({ $0.0 > date }).min(by: { $0.0 < $1.0 }) {
            return (next.1, SkyText.duration(next.0.timeIntervalSince(date)))
        }
        let value = isPolarDay ? L("Kutup gündüzü", "Polar day") : isPolarNight ? L("Kutup gecesi", "Polar night") : "—"
        return (L("Sıradaki", "Next"), value)
    }
}
