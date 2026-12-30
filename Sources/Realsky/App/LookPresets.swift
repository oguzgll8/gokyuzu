// Realsky — one-click looks: four built in, plus the ones the user saves.

import Foundation

struct LookPreset: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var look: RenderSettings

    private enum CodingKeys: String, CodingKey { case id, name, look }

    init(name: String, look: RenderSettings) {
        self.name = name
        self.look = look
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        look = try c.decode(RenderSettings.self, forKey: .look).clamped.look
    }
}

/// Decodes to nil instead of failing, so one damaged entry does not lose the whole list.
struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) { value = try? T(from: decoder) }
}

enum BuiltInLook: CaseIterable {
    case calm, cinematic, focus, battery

    var name: String {
        switch self {
        case .calm: return L("Sakin", "Calm")
        case .cinematic: return L("Sinematik", "Cinematic")
        case .focus: return L("Odak", "Focus")
        case .battery: return L("Pil dostu", "Battery")
        }
    }

    var help: String {
        switch self {
        case .calm: return L("Yumuşak renkler, tepeler ve hafif bulutlar", "Soft colors, hills and light clouds")
        case .cinematic: return L("Canlı renkler, dağlar ve parlak yıldızlar", "Rich colors, mountains and bright stars")
        case .focus: return L("Sade renkler, hareketsiz ve loş gökyüzü", "Muted colors, a still and dim sky")
        case .battery: return L("Doğal renkler, en az animasyon", "Natural colors, minimal animation")
        }
    }

    var symbol: String {
        switch self {
        case .calm: return "cloud.fill"
        case .cinematic: return "film.fill"
        case .focus: return "scope"
        case .battery: return "leaf.fill"
        }
    }

    var look: RenderSettings {
        var s = RenderSettings()
        switch self {
        case .calm:
            s.theme = .pastel; s.horizon = .hills; s.decorClouds = true; s.shootingStars = false
            s.sunGlow = 0.8; s.starBrightness = 0.8; s.nightDim = 0.15
        case .cinematic:
            s.theme = .vivid; s.horizon = .mountains; s.decorClouds = true
            s.sunGlow = 1.4; s.starBrightness = 1.3; s.dayDepth = 0.4
        case .focus:
            s.theme = .mono; s.twinkle = false; s.shootingStars = false; s.showMilkyWay = false; s.showPlanets = false
            s.sunGlow = 0.5; s.starBrightness = 0.6; s.nightDim = 0.3; s.dayDepth = 0.4
        case .battery:
            s.twinkle = false; s.shootingStars = false; s.maxFPS = 15
        }
        return s
    }
}

extension RenderSettings {
    /// Only what a preset may touch. Live weather is left out (it sends the location to Open-Meteo), and so is
    /// following Dark Mode, which is a habit rather than a look.
    var look: RenderSettings {
        var s = self
        s.showWeather = false; s.followDarkMode = RenderSettings().followDarkMode; s.lowPower = false; s.meteorRate = 1
        return s
    }

    /// These settings with another look.
    func withLook(_ other: RenderSettings) -> RenderSettings {
        var s = other
        s.showWeather = showWeather; s.followDarkMode = followDarkMode; s.lowPower = lowPower; s.meteorRate = meteorRate
        return s
    }

    static let fpsChoices = [15, 30, 60]

    /// Stored numbers forced back into the ranges the panel offers.
    var clamped: RenderSettings {
        var s = self
        s.sunGlow = min(2, max(0, sunGlow)); s.starBrightness = min(2, max(0, starBrightness))
        s.nightDim = min(1, max(0, nightDim)); s.dayDepth = min(1, max(0, dayDepth))
        if !Self.fpsChoices.contains(maxFPS) { s.maxFPS = 30 }
        return s
    }
}
