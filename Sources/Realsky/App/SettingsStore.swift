// Realsky — persisted user settings (UserDefaults).

import Foundation
import Combine

enum AppDefaults {
    static let bundleID = "com.gokyuzu.app"

    /// Same domain for the .app bundle and the bare `swift build` binary (CLI renders read the stored location).
    /// GOKYUZU_SUITE=name: isolated settings for test runs (never the user's own).
    static let testSuite: String? = ProcessInfo.processInfo.environment["GOKYUZU_SUITE"].flatMap { $0.isEmpty ? nil : $0 }

    static let store: UserDefaults = {
        if let testSuite { return UserDefaults(suiteName: testSuite) ?? .standard }
        if Bundle.main.bundleIdentifier == bundleID { return .standard }
        return UserDefaults(suiteName: bundleID) ?? .standard
    }()

    static func decode<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = store.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    static func encode<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) { store.set(data, forKey: key) }
    }

    static func bool(_ key: String, default value: Bool) -> Bool {
        store.object(forKey: key) == nil ? value : store.bool(forKey: key)
    }
}

final class SettingsStore: ObservableObject {
    private enum Key {
        static let render = "render"
        static let location = "location"
        static let autoLocation = "autoLocation"
        static let panorama = "panorama"
        static let soundEnabled = "soundEnabled"
        static let soundVolume = "soundVolume"
        static let batterySaver = "batterySaver"
        static let wallpaperSync = "wallpaperSync"
        static let disabledScreens = "disabledScreens"
        static let presets = "lookPresets"
    }

    @Published var render: RenderSettings { didSet { if render != oldValue { AppDefaults.encode(render, key: Key.render) } } }
    @Published var location: GeoLocation { didSet { if location != oldValue { AppDefaults.encode(location, key: Key.location) } } }
    @Published var autoLocation: Bool { didSet { AppDefaults.store.set(autoLocation, forKey: Key.autoLocation) } }
    @Published var panorama: Bool { didSet { AppDefaults.store.set(panorama, forKey: Key.panorama) } }
    @Published var soundEnabled: Bool { didSet { AppDefaults.store.set(soundEnabled, forKey: Key.soundEnabled) } }
    @Published var soundVolume: Double { didSet { AppDefaults.store.set(soundVolume, forKey: Key.soundVolume) } }
    @Published var batterySaver: Bool { didSet { AppDefaults.store.set(batterySaver, forKey: Key.batterySaver) } }
    @Published var wallpaperSync: Bool { didSet { AppDefaults.store.set(wallpaperSync, forKey: Key.wallpaperSync) } }
    @Published var disabledScreens: Set<String> { didSet { AppDefaults.store.set(Array(disabledScreens), forKey: Key.disabledScreens) } }

    @Published var language: LanguagePref { didSet { Lang.preference = language } }
    @Published private(set) var presets: [LookPreset] { didSet { AppDefaults.encode(presets, key: Key.presets) } }
    /// Look before and after the last preset / reset, for undo. Not saved.
    @Published private var lastLookChange: (before: RenderSettings, after: RenderSettings)?

    init() {
        render = Self.storedRender()
        let stored = AppDefaults.decode(GeoLocation.self, key: Key.location)
        location = stored?.rounded ?? .istanbul
        if let stored, stored != stored.rounded { AppDefaults.encode(stored.rounded, key: Key.location) }   // before 1.3: exact
        autoLocation = AppDefaults.bool(Key.autoLocation, default: false)
        panorama = AppDefaults.bool(Key.panorama, default: true)
        soundEnabled = AppDefaults.bool(Key.soundEnabled, default: false)
        soundVolume = AppDefaults.store.object(forKey: Key.soundVolume) == nil ? 0.5 : AppDefaults.store.double(forKey: Key.soundVolume)
        batterySaver = AppDefaults.bool(Key.batterySaver, default: true)
        wallpaperSync = AppDefaults.bool(Key.wallpaperSync, default: false)
        disabledScreens = Set(AppDefaults.store.stringArray(forKey: Key.disabledScreens) ?? [])
        language = Lang.preference
        presets = (AppDefaults.decode([Lossy<LookPreset>].self, key: Key.presets) ?? []).compactMap(\.value)
    }

    // MARK: Look presets

    func applyLook(_ look: RenderSettings) {
        let before = render
        render = before.withLook(look)
        if render != before { lastLookChange = (before, render) }
    }

    /// Offered until the look is changed by hand, so undo never throws away newer edits.
    var canUndoLook: Bool { lastLookChange?.after.look == render.look }

    func undoLook() {
        guard canUndoLook, let change = lastLookChange else { return }
        render = render.withLook(change.before)
        lastLookChange = nil
    }

    func savePreset(name: String) {
        presets.append(LookPreset(name: name, look: render.look))
    }

    func renamePreset(_ id: UUID, to name: String) {
        guard let i = presets.firstIndex(where: { $0.id == id }) else { return }
        presets[i].name = name
    }

    func deletePreset(_ id: UUID) {
        presets.removeAll { $0.id == id }
    }

    /// Stored values only, for the CLI (no ObservableObject needed).
    static func storedLocation() -> GeoLocation {
        AppDefaults.decode(GeoLocation.self, key: Key.location) ?? .istanbul
    }

    static func storedRender() -> RenderSettings {
        AppDefaults.decode(RenderSettings.self, key: Key.render)?.clamped ?? RenderSettings()
    }
}
