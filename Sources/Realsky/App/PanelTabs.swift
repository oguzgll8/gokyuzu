// Realsky — the panel's tabs: look, sky, sound, location, system.

import SwiftUI
import AppKit

// MARK: - Look

struct LookTab: View {
    @ObservedObject var settings: SettingsStore
    @State private var naming = false
    @State private var newName = ""

    private let standard = RenderSettings()

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            presets
            VStack(alignment: .leading, spacing: 7) {
                SectionTitle(L("Tema", "Theme"))
                HStack(spacing: 8) {
                    ForEach(SkyTheme.allCases, id: \.self) { theme in
                        ThemeChip(theme: theme, selected: settings.render.theme == theme) { settings.render.theme = theme }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 7) {
                SectionTitle(L("Ufuk", "Horizon"))
                HStack(spacing: 6) {
                    ForEach(HorizonStyle.allCases, id: \.self) { h in
                        HorizonChip(horizon: h, selected: settings.render.horizon == h) { settings.render.horizon = h }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                SectionTitle(L("Işık", "Light"))
                SliderRow(symbol: "sun.max.fill", title: L("Güneş parıltısı", "Sun glow"),
                          value: $settings.render.sunGlow, range: 0...2, standard: standard.sunGlow)
                SliderRow(symbol: "star.fill", title: L("Yıldız parlaklığı", "Star brightness"),
                          value: $settings.render.starBrightness, range: 0...2, standard: standard.starBrightness)
                    .disabled(!settings.render.showStars)
                SliderRow(symbol: "sun.haze.fill", title: L("Gündüz koyuluğu", "Daytime depth"),
                          value: $settings.render.dayDepth, range: 0...1, standard: standard.dayDepth)
                SliderRow(symbol: "moon.haze.fill", title: L("Gece karartma", "Night dimming"),
                          value: $settings.render.nightDim, range: 0...1, standard: standard.nightDim)
            }
            SwitchRow(title: L("Karanlık modda göğü koyulaştır", "Deeper sky in Dark Mode"),
                      isOn: $settings.render.followDarkMode)
                .help(L("Mac karanlık moddayken gündüz göğü koyulaşır", "Deepens the daytime sky while your Mac is in Dark Mode"))
        }
    }

    // MARK: Presets

    private var presets: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                SectionTitle(L("Hazır görünümler", "Presets"))
                Spacer()
                if settings.canUndoLook {
                    Button { settings.undoLook() } label: {
                        Label(L("Geri al", "Undo"), systemImage: "arrow.uturn.backward")
                    }
                    .help(L("Önceki görünüme dön", "Go back to the previous look"))
                }
                Button(L("Sıfırla", "Reset")) { settings.applyLook(standard) }
                    .disabled(settings.render.look == standard)
                    .help(L("Tema, ufuk, ışık, akıcılık ve gökyüzünde görünenleri ilk hâline döndürür",
                            "Puts theme, horizon, light, smoothness and what the sky shows back to how they came"))
                Button(L("Kaydet", "Save")) { newName = ""; naming = true }
                    .disabled(naming)
                    .help(L("Bu görünümü kendi adınla kaydet", "Save this look under your own name"))
            }
            .controlSize(.small)
            .frame(height: 18)
            HStack(spacing: 8) {
                ForEach(BuiltInLook.allCases, id: \.self) { preset in
                    PresetChip(preset: preset, selected: settings.render.look == preset.look.look) {
                        settings.applyLook(preset.look)
                    }
                }
            }
            ForEach(settings.presets) { SavedPresetRow(settings: settings, preset: $0) }
            if naming {
                NameField(text: $newName, prompt: L("Görünümün adı", "Name for this look"),
                          onSave: { settings.savePreset(name: $0); naming = false },
                          onCancel: { naming = false })
            }
        }
    }
}

/// One of the user's own looks: click to apply, the menu renames or deletes it.
private struct SavedPresetRow: View {
    @ObservedObject var settings: SettingsStore
    let preset: LookPreset

    private enum Mode { case normal, renaming, deleting }
    @State private var mode: Mode = .normal
    @State private var name = ""

    var body: some View {
        switch mode {
        case .normal: row
        case .renaming:
            NameField(text: $name, prompt: L("Yeni ad", "New name"),
                      onSave: { settings.renamePreset(preset.id, to: $0); mode = .normal },
                      onCancel: { mode = .normal })
        case .deleting:
            HStack(spacing: 6) {
                Text(L("“\(preset.name)” silinsin mi?", "Delete “\(preset.name)”?")).lineLimit(1)
                Spacer(minLength: 4)
                Button(L("Vazgeç", "Cancel")) { mode = .normal }.keyboardShortcut(.cancelAction)
                Button(L("Sil", "Delete"), role: .destructive) { settings.deletePreset(preset.id) }
            }
            .font(.system(size: 12))
            .controlSize(.small)
            .frame(height: 26)
        }
    }

    private var row: some View {
        let selected = settings.render.look == preset.look
        return HStack(spacing: 4) {
            Button { settings.applyLook(preset.look) } label: {
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(LinearGradient(colors: PhaseStyle.themeSwatch(preset.look.theme), startPoint: .top, endPoint: .bottom))
                        .frame(width: 24, height: 16)
                    Text(preset.name).font(.system(size: 12, weight: selected ? .semibold : .regular)).lineLimit(1)
                    Spacer(minLength: 0)
                    if selected {
                        Image(systemName: "checkmark").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.accentColor)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(preset.name)
            .accessibilityAddTraits(selected ? .isSelected : [])

            Menu {
                Button(L("Yeniden adlandır", "Rename")) { name = preset.name; mode = .renaming }
                Button(L("Sil…", "Delete…"), role: .destructive) { mode = .deleting }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(L("\(preset.name) seçenekleri", "Options for \(preset.name)"))
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(selected ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.05)))
    }
}

private struct NameField: View {
    @Binding var text: String
    let prompt: String
    let onSave: (String) -> Void
    let onCancel: () -> Void
    @FocusState private var focused: Bool

    private var trimmed: String { String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40)) }

    var body: some View {
        HStack(spacing: 6) {
            TextField(prompt, text: $text)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit(save)
            Button(L("Vazgeç", "Cancel"), action: onCancel).keyboardShortcut(.cancelAction)
            Button(L("Kaydet", "Save"), action: save).disabled(trimmed.isEmpty)
        }
        .controlSize(.small)
        .frame(height: 26)
        .onAppear { focused = true }
    }

    private func save() {
        if !trimmed.isEmpty { onSave(trimmed) }
    }
}

// MARK: - Sky

struct SkyTab: View {
    @ObservedObject var settings: SettingsStore
    let clock: SkyClock
    let weather: WeatherService
    @ObservedObject var events: SkyEventList

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                SectionTitle(L("Gökyüzünde görünenler", "Show in the sky"))
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                    ToggleChip(symbol: "sparkles", title: L("Yıldızlar", "Stars"), isOn: $settings.render.showStars)
                    ToggleChip(symbol: "sparkle", title: L("Parıldama", "Twinkling"), isOn: $settings.render.twinkle)
                        .disabled(!settings.render.showStars)
                    ToggleChip(symbol: "point.3.connected.trianglepath.dotted", title: L("Takımyıldızları", "Constellations"),
                               isOn: $settings.render.showConstellations)
                        .disabled(!settings.render.showStars)
                    ToggleChip(symbol: "wand.and.stars", title: L("Kayan yıldızlar", "Shooting stars"), isOn: $settings.render.shootingStars)
                        .disabled(!settings.render.showStars)
                    ToggleChip(symbol: "aqi.medium", title: L("Samanyolu", "Milky Way"), isOn: $settings.render.showMilkyWay)
                    ToggleChip(symbol: "smallcircle.filled.circle", title: L("Gezegenler", "Planets"), isOn: $settings.render.showPlanets)
                    ToggleChip(symbol: "moon.fill", title: L("Ay", "Moon"), isOn: $settings.render.showMoon)
                    ToggleChip(symbol: "cloud.fill", title: L("Süs bulutları", "Decorative clouds"), isOn: $settings.render.decorClouds)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                SwitchRow(title: L("Canlı hava", "Live weather"),
                          caption: L("Bulunduğun yerin bulutunu, yağmurunu ve sisini gösterir. Yaklaşık konumun Open-Meteo’ya gider.",
                                     "Shows the clouds, rain and fog where you are. Your approximate location goes to Open-Meteo."),
                          isOn: $settings.render.showWeather)
                if settings.render.showWeather {
                    WeatherStatus(weather: weather, location: settings.location)
                    Link("Open-Meteo.com (CC BY 4.0)", destination: URL(string: "https://open-meteo.com")!)
                        .font(.system(size: 10))
                }
            }
            if !events.items.isEmpty {
                VStack(alignment: .leading, spacing: 7) {
                    SectionTitle(L("Yaklaşan gök olayları", "Coming up"))
                    VStack(spacing: 4) {
                        ForEach(events.items) { event in
                            Button { clock.preview(moment(of: event)) } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: event.symbol).frame(width: 18).foregroundStyle(.secondary)
                                    Text(event.title).lineLimit(2).multilineTextAlignment(.leading)
                                    Spacer(minLength: 4)
                                    Text(SkyText.dayTitle(event.date, tz: settings.location.timeZone)).foregroundStyle(.secondary).fixedSize()
                                }
                                .font(.system(size: 12))
                                .contentShape(Rectangle())
                                .padding(.horizontal, 9).padding(.vertical, 6)
                            }
                            .buttonStyle(RowButtonStyle())
                            .help(L("Bu anı önizle", "Preview this moment"))
                            .accessibilityHint(L("Bu anı önizler", "Previews this moment"))
                        }
                    }
                }
            }
        }
        .onAppear { events.refresh(for: settings.location) }
        .onChange(of: settings.location) { _, new in events.refresh(for: new) }
    }

    /// The Moon can be full at noon, when it is below the horizon: show that evening instead.
    private func moment(of event: SkyEvent) -> Date {
        let location = settings.location
        guard event.symbol == "moonphase.full.moon",
              Astronomy.snapshot(date: event.date, location: location).moon.position.altitude < 0.1 else { return event.date }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = location.timeZone
        return cal.date(bySettingHour: 23, minute: 0, second: 0, of: event.date) ?? event.date
    }
}

/// The next sky events, computed in the background and kept until the day, place or language changes.
final class SkyEventList: ObservableObject {
    @Published private(set) var items: [SkyEvent] = []
    private var key = ""

    func refresh(for location: GeoLocation) {
        let now = Date()
        let newKey = "\(DayInfo.key(for: now, location: location))|\(Lang.isTurkish)"
        guard newKey != key else { return }
        key = newKey
        DispatchQueue.global(qos: .userInitiated).async {
            let found = SkyEvents.upcoming(from: now, location: location)
            DispatchQueue.main.async { if self.key == newKey { self.items = found } }
        }
    }
}

/// What the live weather shows right now, how old it is, and what went wrong.
private struct WeatherStatus: View {
    @ObservedObject var weather: WeatherService
    let location: GeoLocation

    var body: some View {
        HStack(spacing: 9) {
            if let error = weather.lastError {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(error)
                    if weather.usable == nil { Caption(L("Gökyüzü şimdilik havasız çizilir.", "The sky is drawn without weather for now.")) }
                    if let updated { Caption(updated) }
                }
                Spacer(minLength: 4)
                Button(L("Yeniden dene", "Try again")) { weather.start(location: location) }.controlSize(.small)
            } else if let w = weather.current {
                Image(systemName: Self.symbol(w)).symbolRenderingMode(.multicolor).frame(width: 20)
                VStack(alignment: .leading, spacing: 1) {
                    Text(Self.summary(w))
                    if let updated { Caption(updated) }
                }
                Spacer(minLength: 0)
            } else {
                ProgressView().controlSize(.small).frame(width: 20)
                Text(L("Hava durumu alınıyor…", "Getting the weather…")).foregroundStyle(.secondary)
                Spacer(minLength: 0)
            }
        }
        .font(.system(size: 12))
        .padding(.horizontal, 9).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.6)))
        .accessibilityElement(children: .contain)
    }

    private var updated: String? {
        guard let last = weather.lastUpdated else { return nil }
        let time = SkyText.time(last, tz: .current)
        return L("Son güncelleme \(time)", "Updated at \(time)")
    }

    private static func symbol(_ w: WeatherInfo) -> String {
        if w.precipitation > 0 { return w.isSnow ? "cloud.snow.fill" : "cloud.rain.fill" }
        if w.fog { return "cloud.fog.fill" }
        return w.cloudCover < 0.2 ? "sun.max.fill" : w.cloudCover < 0.7 ? "cloud.sun.fill" : "cloud.fill"
    }

    private static func summary(_ w: WeatherInfo) -> String {
        let clouds = L("\(SkyText.percent(w.cloudCover)) bulut", "\(SkyText.percent(w.cloudCover)) cloud")
        if w.precipitation > 0 {
            let amount = w.precipitation.formatted(.number.precision(.fractionLength(1)).locale(Lang.numberLocale))
            return (w.isSnow ? L("Kar", "Snow") : L("Yağmur", "Rain")) + " · \(amount) " + L("mm/sa", "mm/h") + " · " + clouds
        }
        if w.fog { return L("Sis", "Fog") + " · " + clouds }
        let name = w.cloudCover < 0.2 ? L("Açık", "Clear") : w.cloudCover < 0.7 ? L("Parçalı bulutlu", "Partly cloudy") : L("Bulutlu", "Cloudy")
        return name + " · " + clouds
    }
}

// MARK: - Sound

struct SoundTab: View {
    @ObservedObject var settings: SettingsStore
    let clock: SkyClock
    let weather: WeatherService

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SwitchRow(title: L("Ortam sesi", "Ambient sound"),
                      caption: L("Gündüz rüzgâr, gece cırcır böcekleri. Ufuk Deniz ise dalgalar, canlı hava açıksa yağmur da duyulur.",
                                 "Wind by day, crickets by night. Waves when the horizon is Sea, and rain when live weather is on."),
                      isOn: $settings.soundEnabled)
            SliderRow(symbol: "speaker.wave.2.fill", title: L("Ses düzeyi", "Volume"),
                      value: $settings.soundVolume, range: 0...1, standard: 0.5)
                .disabled(!settings.soundEnabled)
                .opacity(settings.soundEnabled ? 1 : 0.5)
            if settings.soundEnabled {
                SoundscapeLabel(clock: clock, horizon: settings.render.horizon,
                                weather: settings.render.showWeather ? weather.usable : nil)
            }
        }
    }
}

private struct SoundscapeLabel: View {
    @ObservedObject var clock: SkyClock
    let horizon: HorizonStyle
    let weather: WeatherInfo?

    var body: some View {
        let wet = (weather?.precipitation ?? 0) >= 0.05, snow = weather?.isSnow ?? false
        var sounds: [String] = []
        if horizon == .sea { sounds.append(L("dalgalar", "waves")) }
        if wet && !snow { sounds.append(L("yağmur", "rain")) }
        if clock.sunAltitudeDeg > -6 {
            sounds.append(L("rüzgâr", "wind"))
        } else {
            sounds.append(wet && snow ? L("kar rüzgârı", "snowy wind") : L("cırcır böcekleri", "crickets"))
        }
        return Label(L("Şu an: ", "Now: ") + sounds.formatted(.list(type: .and).locale(Lang.locale)), systemImage: "waveform")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}

// MARK: - Location

struct LocationTab: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var locator: LocationService
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "mappin.circle.fill")
                    .font(.system(size: 26))
                    .symbolRenderingMode(.multicolor)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(settings.location.displayName).font(.headline)
                    Text(coordinateText(settings.location))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if locator.isLocating { ProgressView().controlSize(.small) }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.6)))

            SwitchRow(title: L("Konumu kendiliğinden bul", "Find my location automatically"),
                      caption: L("macOS bir kez izin ister. İzin vermek istemezsen aşağıdan şehir seçebilirsin.",
                                 "macOS asks for permission once. If you would rather not, pick a city below."),
                      isOn: $settings.autoLocation)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField(L("Şehir ara", "Search for a city"), text: $query)
                    .textFieldStyle(.plain)
                    .accessibilityLabel(L("Şehir ara", "Search for a city"))
                    .onSubmit { locator.search(query) }
                if locator.isSearching {
                    ProgressView().controlSize(.small)
                } else if !query.isEmpty {
                    Button { query = ""; locator.clearResults() } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(L("Aramayı temizle", "Clear search"))
                    Button(L("Ara", "Search")) { locator.search(query) }.controlSize(.small)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(.quaternary.opacity(0.6)))

            if !locator.results.isEmpty {
                VStack(spacing: 2) {
                    ForEach(locator.results.prefix(5)) { r in
                        Button {
                            settings.autoLocation = false
                            settings.location = r.location
                            query = ""
                            locator.clearResults()
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(r.location.name)
                                    Text(r.detail).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(r.location.timeZoneID).font(.caption2).foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                            .padding(.horizontal, 8).padding(.vertical, 5)
                        }
                        .buttonStyle(RowButtonStyle())
                    }
                }
            }

            if let status = locator.statusText { Caption(status) }

            if settings.location != .istanbul {
                Button(L("Varsayılana dön (İstanbul)", "Back to default (Istanbul)")) {
                    settings.autoLocation = false
                    settings.location = .istanbul
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
    }

    private func coordinateText(_ l: GeoLocation) -> String {
        func part(_ v: Double, _ positive: String, _ negative: String) -> String {
            String(format: "%.2f° %@", locale: Lang.numberLocale, abs(v), v >= 0 ? positive : negative)
        }
        return part(l.latitudeDeg, L("K", "N"), L("G", "S")) + " · " + part(l.longitudeDeg, L("D", "E"), L("B", "W")) + " · " + l.timeZoneID
    }
}

// MARK: - System

struct SystemTab: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var power: PowerMonitor
    @ObservedObject var loginItem: LoginItem

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text(L("Dil", "Language")).accessibilityHidden(true)
                Spacer()
                Picker(L("Dil", "Language"), selection: $settings.language) {
                    Text(L("Sistem dili", "System language")).tag(LanguagePref.system)
                    Text("Türkçe").tag(LanguagePref.tr)
                    Text("English").tag(LanguagePref.en)
                }
                .labelsHidden()
                .fixedSize()
            }

            SwitchRow(title: L("Oturum açılışında başlat", "Open at login"), caption: loginItem.message,
                      isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.set($0) }))

            VStack(alignment: .leading, spacing: 6) {
                Picker(selection: $settings.render.maxFPS) {
                    ForEach(RenderSettings.fpsChoices, id: \.self) { Text("\($0)").tag($0) }
                } label: {
                    Text(L("Akıcılık (saniyede kare)", "Smoothness (frames per second)")).frame(maxWidth: .infinity, alignment: .leading)
                }
                .pickerStyle(.segmented)
                .accessibilityLabel(L("Akıcılık", "Smoothness"))
                Caption(L("15 pili en az harcar, 30 dengelidir, 60 en akıcı ama en çok pil harcayandır. Gökyüzü hareketsizken yeniden çizilmez.",
                          "15 uses the least battery, 30 is balanced, 60 is smoothest but uses the most. A still sky is not redrawn."))
            }

            SwitchRow(title: L("Pil tasarrufu", "Battery saver"),
                      caption: settings.batterySaver && power.shouldSavePower
                        ? L("Şu an etkin: animasyonlar azaltıldı.", "Active now: animations are reduced.")
                        : L("Pilde veya Düşük Güç Modu’nda animasyonları azaltır.", "Reduces animations on battery or in Low Power Mode."),
                      isOn: $settings.batterySaver)

            SwitchRow(title: L("Ekranlar tek panorama", "One panorama across displays"),
                      caption: L("Birden çok ekranda gökyüzü kesintisiz uzanır.", "With several displays, the sky continues from one to the next."),
                      isOn: $settings.panorama)
            let screens = NSScreen.screens
            let someOff = screens.contains { !ScreenChoice.isOn($0.stableID, name: $0.localizedName, disabled: settings.disabledScreens) }
            if screens.count > 1 || someOff {
                VStack(alignment: .leading, spacing: 6) {
                    Caption(L("Gökyüzü hangi ekranlarda?", "Which displays show the sky?"))
                    ForEach(screens, id: \.stableID) { screen in
                        Toggle(screen.localizedName, isOn: Binding(
                            get: { ScreenChoice.isOn(screen.stableID, name: screen.localizedName, disabled: settings.disabledScreens) },
                            set: { on in
                                settings.disabledScreens = ScreenChoice.setting(
                                    on, screen.stableID, name: screen.localizedName, in: settings.disabledScreens,
                                    all: screens.map { ($0.stableID, $0.localizedName) })
                            }))
                        .toggleStyle(.checkbox)
                    }
                }
            }

            SwitchRow(title: L("Duvar kâğıdını ve kilit ekranını eşitle", "Match wallpaper and lock screen"),
                      caption: L("10 dakikada bir gerçek duvar kâğıdını günceller. Kapatınca eski duvar kâğıdın geri gelir; öteki masaüstlerinde (Spaces) oraya geçtiğinde, uygulama açıkken. Hareketli ya da dönüşümlü duvar kâğıdını Sistem Ayarları’ndan yeniden seçmen gerekir.",
                                 "Updates the real wallpaper every 10 minutes. Turning it off brings your old wallpaper back; on other Spaces when you go there while the app is open. A moving or rotating wallpaper has to be chosen again in System Settings."),
                      isOn: $settings.wallpaperSync)
        }
    }
}
