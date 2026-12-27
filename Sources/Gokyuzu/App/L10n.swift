// Gökyüzü — inline two-language strings: L("Ayarlar", "Settings").

import Foundation

enum LanguagePref: String, CaseIterable { case system, tr, en }

enum Lang {
    static let key = "language"

    static var preference: LanguagePref {
        get { AppDefaults.store.string(forKey: key).flatMap(LanguagePref.init) ?? .system }
        set { AppDefaults.store.set(newValue.rawValue, forKey: key) }
    }

    static var isTurkish: Bool {
        switch preference {
        case .tr: return true
        case .en: return false
        case .system: return (Locale.preferredLanguages.first ?? "tr").hasPrefix("tr")
        }
    }
}

func L(_ tr: String, _ en: String) -> String { Lang.isTurkish ? tr : en }
