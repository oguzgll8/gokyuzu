// Gökyüzü — shared contract between modules.
// OWNER: main session only. Agents must NOT edit this file; if a change is needed, report it.
//
// Module ownership (one writer per folder):
//   Astro/   — astronomy engine + star catalog   (implements `enum Astronomy`)
//   Render/  — Metal sky renderer                 (implements `final class SkyRenderView`, `enum SkyImageRenderer`)
//   App/     — menu bar app, windows, settings, audio, build script (implements `main.swift`)
//
// Conventions:
//   * Angles in this file are RADIANS unless the name says Deg.
//   * Azimuth: measured from North, clockwise (N = 0, E = π/2, S = π, W = 3π/2).
//   * Altitude: 0 at the horizon, +π/2 at zenith, negative below horizon.

import Foundation
import simd

// MARK: - Location

public struct GeoLocation: Codable, Equatable {
    public var latitudeDeg: Double      // +north
    public var longitudeDeg: Double     // +east
    public var name: String             // e.g. "İstanbul"
    public var timeZoneID: String       // e.g. "Europe/Istanbul"

    public init(latitudeDeg: Double, longitudeDeg: Double, name: String, timeZoneID: String) {
        self.latitudeDeg = latitudeDeg
        self.longitudeDeg = longitudeDeg
        self.name = name
        self.timeZoneID = timeZoneID
    }

    public static let istanbul = GeoLocation(latitudeDeg: 41.0082, longitudeDeg: 28.9784,
                                             name: "İstanbul", timeZoneID: "Europe/Istanbul")
}

// MARK: - Sky geometry

public struct HorizontalCoord: Equatable {
    public var altitude: Double
    public var azimuth: Double
    public init(altitude: Double, azimuth: Double) { self.altitude = altitude; self.azimuth = azimuth }
}

public enum DayPhase: String, Codable, CaseIterable {
    case night                 // sun < -18°
    case astronomicalTwilight  // -18° … -12°
    case nauticalTwilight      // -12° … -6°
    case civilTwilight         // -6° … -0.833°
    case goldenHour            // -0.833° … +6°
    case day                   // > +6°
}

public struct MoonInfo {
    public var position: HorizontalCoord
    public var phase: Double            // 0 = new, 0.25 = first quarter, 0.5 = full, 0.75 = last quarter
    public var illumination: Double     // 0…1 illuminated fraction
    public var angularDiameterDeg: Double
    public init(position: HorizontalCoord, phase: Double, illumination: Double, angularDiameterDeg: Double) {
        self.position = position; self.phase = phase; self.illumination = illumination
        self.angularDiameterDeg = angularDiameterDeg
    }
}

public struct PlanetInfo {
    public var name: String             // "Venüs", "Mars", "Jüpiter", "Satürn", "Merkür"
    public var position: HorizontalCoord
    public var magnitude: Double
    public var color: SIMD3<Float>      // linear RGB 0…1
    public init(name: String, position: HorizontalCoord, magnitude: Double, color: SIMD3<Float>) {
        self.name = name; self.position = position; self.magnitude = magnitude; self.color = color
    }
}

public struct StarPoint {
    public var position: HorizontalCoord
    public var magnitude: Float         // visual magnitude (smaller = brighter)
    public var bv: Float                // B–V color index (≈ -0.4 blue … +2.0 red)
    public init(position: HorizontalCoord, magnitude: Float, bv: Float) {
        self.position = position; self.magnitude = magnitude; self.bv = bv
    }
}

public struct LineSegment {
    public var a: Int32                 // index into SkySnapshot.stars
    public var b: Int32
    public init(a: Int32, b: Int32) { self.a = a; self.b = b }
}

/// Current weather at the location (optional, from the free keyless Open-Meteo API; App/ fetches it).
public struct WeatherInfo: Equatable {
    public var cloudCover: Double       // 0…1 total
    public var lowCloud: Double         // 0…1 (heavy, grey, near horizon)
    public var midCloud: Double         // 0…1
    public var highCloud: Double        // 0…1 (thin cirrus, catches sunset colors)
    public var precipitation: Double    // mm/h
    public var isSnow: Bool
    public var fog: Bool
    public var fetchedAt: Date
    public init(cloudCover: Double, lowCloud: Double, midCloud: Double, highCloud: Double,
                precipitation: Double, isSnow: Bool, fog: Bool, fetchedAt: Date) {
        self.cloudCover = cloudCover; self.lowCloud = lowCloud; self.midCloud = midCloud; self.highCloud = highCloud
        self.precipitation = precipitation; self.isSnow = isSnow; self.fog = fog; self.fetchedAt = fetchedAt
    }
}

/// Everything the renderer needs for one moment in time.
public struct SkySnapshot {
    /// nil = clear sky (weather off, offline, or not fetched yet). Set by App/ after Astronomy.snapshot().
    public var weather: WeatherInfo? = nil
    public var date: Date
    public var location: GeoLocation
    public var sun: HorizontalCoord
    public var phase: DayPhase
    public var isMorning: Bool          // true before solar noon (dawn colors vs dusk colors)
    public var moon: MoonInfo
    public var planets: [PlanetInfo]
    public var stars: [StarPoint]       // full catalog, current alt/az (stars below horizon included)
    public var constellationLines: [LineSegment]
    public var galacticCenter: HorizontalCoord   // for Milky Way band
    public var galacticNorthPole: HorizontalCoord
    public init(date: Date, location: GeoLocation, sun: HorizontalCoord, phase: DayPhase, isMorning: Bool,
                moon: MoonInfo, planets: [PlanetInfo], stars: [StarPoint], constellationLines: [LineSegment],
                galacticCenter: HorizontalCoord, galacticNorthPole: HorizontalCoord) {
        self.date = date; self.location = location; self.sun = sun; self.phase = phase; self.isMorning = isMorning
        self.moon = moon; self.planets = planets; self.stars = stars; self.constellationLines = constellationLines
        self.galacticCenter = galacticCenter; self.galacticNorthPole = galacticNorthPole
    }
}

/// Key times for one local calendar day. nil = event does not happen that day (polar regions).
public struct SunTimes {
    public var astronomicalDawn: Date?
    public var nauticalDawn: Date?
    public var civilDawn: Date?
    public var sunrise: Date?
    public var goldenHourMorningEnd: Date?   // sun reaches +6°
    public var solarNoon: Date
    public var goldenHourEveningStart: Date? // sun falls to +6°
    public var sunset: Date?
    public var civilDusk: Date?
    public var nauticalDusk: Date?
    public var astronomicalDusk: Date?
    public init(astronomicalDawn: Date?, nauticalDawn: Date?, civilDawn: Date?, sunrise: Date?,
                goldenHourMorningEnd: Date?, solarNoon: Date, goldenHourEveningStart: Date?, sunset: Date?,
                civilDusk: Date?, nauticalDusk: Date?, astronomicalDusk: Date?) {
        self.astronomicalDawn = astronomicalDawn; self.nauticalDawn = nauticalDawn; self.civilDawn = civilDawn
        self.sunrise = sunrise; self.goldenHourMorningEnd = goldenHourMorningEnd; self.solarNoon = solarNoon
        self.goldenHourEveningStart = goldenHourEveningStart; self.sunset = sunset; self.civilDusk = civilDusk
        self.nauticalDusk = nauticalDusk; self.astronomicalDusk = astronomicalDusk
    }
}

// Astro/ must provide exactly:
//   public enum Astronomy {
//       static func snapshot(date: Date, location: GeoLocation) -> SkySnapshot      // fast: < 5 ms
//       static func sunTimes(on day: Date, location: GeoLocation) -> SunTimes      // day in location's time zone
//       static func sunAltitudeDeg(date: Date, location: GeoLocation) -> Double    // cheap, for the timeline graph
//   }

// MARK: - Rendering settings

public enum SkyTheme: String, Codable, CaseIterable {
    case natural    // physically inspired, default
    case pastel     // soft, low-contrast (closest to the minimal look)
    case vivid      // saturated sunsets
    case mono       // desaturated, calm (for focus)
}

public enum HorizonStyle: String, Codable, CaseIterable {
    case none       // pure sky
    case hills
    case mountains
    case sea
    case city
}

public struct RenderSettings: Codable, Equatable {
    public var theme: SkyTheme = .natural
    public var horizon: HorizonStyle = .none
    public var showStars = true
    public var twinkle = true
    public var showConstellations = false
    public var showMilkyWay = true
    public var showMoon = true
    public var showPlanets = true
    public var shootingStars = true
    public var sunGlow: Double = 1.0          // 0…2
    public var starBrightness: Double = 1.0   // 0…2
    public var nightDim: Double = 0.0         // 0…1 extra darkening at night (eye comfort)
    public var maxFPS: Int = 30               // renderer caps itself; drops to ~1 fps when nothing animates
    public var lowPower = false               // no twinkle/shooting stars, 1 fps
    public var showWeather = false            // draw clouds/rain/fog from SkySnapshot.weather
    public var dayDepth: Double = 0.0         // 0…1 deeper, darker daytime blue (zenith darkening + vignette)
    public var decorClouds = false            // a few slow high clouds when the real sky is clear
    public var followDarkMode = false         // App/ raises dayDepth while macOS is in Dark Mode
    public var meteorRate: Double = 1         // shooting star frequency; set by App/ on meteor-shower nights, never saved
    public init() {}

    // Tolerant decoding: settings saved by an older version (missing keys) keep their values instead of resetting.
    private enum CodingKeys: String, CodingKey {
        case theme, horizon, showStars, twinkle, showConstellations, showMilkyWay, showMoon, showPlanets,
             shootingStars, sunGlow, starBrightness, nightDim, maxFPS, lowPower, showWeather,
             dayDepth, decorClouds, followDarkMode
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = RenderSettings()
        theme = (try? c.decodeIfPresent(SkyTheme.self, forKey: .theme)) ?? d.theme
        horizon = (try? c.decodeIfPresent(HorizonStyle.self, forKey: .horizon)) ?? d.horizon
        showStars = (try? c.decodeIfPresent(Bool.self, forKey: .showStars)) ?? d.showStars
        twinkle = (try? c.decodeIfPresent(Bool.self, forKey: .twinkle)) ?? d.twinkle
        showConstellations = (try? c.decodeIfPresent(Bool.self, forKey: .showConstellations)) ?? d.showConstellations
        showMilkyWay = (try? c.decodeIfPresent(Bool.self, forKey: .showMilkyWay)) ?? d.showMilkyWay
        showMoon = (try? c.decodeIfPresent(Bool.self, forKey: .showMoon)) ?? d.showMoon
        showPlanets = (try? c.decodeIfPresent(Bool.self, forKey: .showPlanets)) ?? d.showPlanets
        shootingStars = (try? c.decodeIfPresent(Bool.self, forKey: .shootingStars)) ?? d.shootingStars
        sunGlow = (try? c.decodeIfPresent(Double.self, forKey: .sunGlow)) ?? d.sunGlow
        starBrightness = (try? c.decodeIfPresent(Double.self, forKey: .starBrightness)) ?? d.starBrightness
        nightDim = (try? c.decodeIfPresent(Double.self, forKey: .nightDim)) ?? d.nightDim
        maxFPS = (try? c.decodeIfPresent(Int.self, forKey: .maxFPS)) ?? d.maxFPS
        lowPower = (try? c.decodeIfPresent(Bool.self, forKey: .lowPower)) ?? d.lowPower
        showWeather = (try? c.decodeIfPresent(Bool.self, forKey: .showWeather)) ?? d.showWeather
        dayDepth = (try? c.decodeIfPresent(Double.self, forKey: .dayDepth)) ?? d.dayDepth
        decorClouds = (try? c.decodeIfPresent(Bool.self, forKey: .decorClouds)) ?? d.decorClouds
        followDarkMode = (try? c.decodeIfPresent(Bool.self, forKey: .followDarkMode)) ?? d.followDarkMode
    }
}

// Render/ must provide exactly:
//   public final class SkyRenderView: NSView {
//       init(frame: NSRect)
//       /// Portion of the combined virtual canvas this view shows, normalized 0…1 (origin bottom-left).
//       /// Single display = (0,0,1,1). Lets multiple displays show one continuous panorama.
//       var canvasRect: CGRect
//       func update(snapshot: SkySnapshot, settings: RenderSettings)   // call ≥ once per 10 s, or on scrub
//       func setPaused(_ paused: Bool)                                  // occluded / screen asleep
//   }
//   public enum SkyImageRenderer {
//       /// Offscreen still image (for optional real wallpaper / lock screen sync and screenshots).
//       static func render(size: CGSize, snapshot: SkySnapshot, settings: RenderSettings) -> CGImage?
//   }
//
// Screen projection (owned by Render/, documented here so App/ can place UI hints):
//   Viewer faces the equator (south in the northern hemisphere, north in the southern).
//   Horizontal: azimuth span of 200° centered on the facing direction maps to canvas x 0…1 (east on the left in the north).
//   Vertical: altitude -8° … +75° maps to canvas y 0…1 (horizon sits a little above the bottom, behind the Dock).
