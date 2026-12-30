// Realsky — inline two-language strings: L("Ayarlar", "Settings").

import Foundation

enum LanguagePref: String, CaseIterable { case system, tr, en }

enum Lang {
    static let key = "language"

    static var preference: LanguagePref = AppDefaults.store.string(forKey: key).flatMap(LanguagePref.init) ?? .system {
        didSet {
            AppDefaults.store.set(preference.rawValue, forKey: key)
            isTurkish = resolve()
        }
    }

    /// Resolved once per change: L() runs for every string on every redraw.
    private(set) static var isTurkish = resolve()

    private static func resolve() -> Bool {
        switch preference {
        case .tr: return true
        case .en: return false
        case .system: return (Locale.preferredLanguages.first ?? "tr").hasPrefix("tr")
        }
    }

    static var numberLocale: Locale { Locale(identifier: isTurkish ? "tr_TR" : "en") }

    /// Dates and times. English keeps the Mac's region (24-hour clock and day order in Türkiye, AM/PM in the US).
    static var locale: Locale {
        if isTurkish { return Locale(identifier: "tr_TR") }
        return Locale(identifier: "en" + (Locale.current.region.map { "_" + $0.identifier } ?? ""))
    }
}

func L(_ tr: String, _ en: String) -> String { Lang.isTurkish ? tr : en }
