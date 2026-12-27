// Gökyüzü — menu bar popover panel (SwiftUI).

import SwiftUI
import AppKit

struct MenuPanel: View {
    @ObservedObject var settings: SettingsStore
    @ObservedObject var clock: SkyClock
    @ObservedObject var locator: LocationService
    @ObservedObject var power: PowerMonitor
    @ObservedObject var loginItem: LoginItem
    @ObservedObject var weather: WeatherService
    var saveFrame: () -> Void

    enum Tab: String, CaseIterable, Identifiable {
        case appearance = "Görünüm", sound = "Ses", location = "Konum", system = "Sistem"
        var id: String { rawValue }
    }

    @State private var tab: Tab = .appearance
    @State private var query = ""
    @State private var showCalendar = false

    private var tz: TimeZone { settings.location.timeZone }
    private var sunAlt: Double { (clock.snapshot?.sun.altitude ?? 0) * 180 / .pi }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            timelineSection
            infoRow
            Picker("", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Group {
                switch tab {
                case .appearance: appearanceTab
                case .sound: soundTab
                case .location: locationTab
                case .system: systemTab
                }
            }
            .transition(.opacity)

            Divider().opacity(0.5)
            footer
        }
        .padding(16)
        .frame(width: 368)
        .animation(.easeInOut(duration: 0.18), value: tab)
    }

    // MARK: Header

    private var header: some View {
        let snap = clock.snapshot
        let phase = snap?.phase ?? .day
        let morning = snap?.isMorning ?? true
        return HStack(alignment: .center, spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(PhaseStyle.gradient(phase, isMorning: morning))
                Image(systemName: SkyText.phaseSymbol(phase, isMorning: morning))
                    .font(.system(size: 19, weight: .semibold))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.white)
            }
            .frame(width: 42, height: 42)
            .shadow(color: .black.opacity(0.15), radius: 3, y: 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(SkyText.phaseName(phase, isMorning: morning, sunAltitudeDeg: sunAlt))
                    .font(.system(size: 17, weight: .semibold))
                HStack(spacing: 4) {
                    Image(systemName: settings.autoLocation ? "location.fill" : "mappin.and.ellipse")
                        .font(.system(size: 10))
                    Text(settings.location.name)
                    Text("·")
                    Text(SkyText.dayTitle(clock.displayDate, tz: tz))
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 3) {
                Text(SkyText.time(clock.displayDate, tz: tz))
                    .font(.system(size: 24, weight: .medium, design: .rounded).monospacedDigit())
                    .contentTransition(.numericText())
                if !clock.isLive {
                    Text(clock.isDemo ? "Oynatılıyor" : "Önizleme")
                        .font(.system(size: 9, weight: .semibold))
                        .textCase(.uppercase)
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.accentColor.opacity(0.18)))
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
    }

    // MARK: Timeline

    @ViewBuilder
    private var timelineSection: some View {
        VStack(spacing: 6) {
            if let day = clock.day {
                SolarTimeline(day: day,
                              displayDate: clock.displayDate,
                              sunAltitudeDeg: sunAlt,
                              isLive: clock.isLive,
                              location: settings.location,
                              onScrubBegin: { clock.beginScrub() },
                              onScrub: { clock.scrub(to: $0) },
                              onScrubEnd: { clock.endScrub() })
                HStack(spacing: 0) {
                    eventLabel("sunrise.fill", day.times.sunrise, fallback: "—")
                    Spacer()
                    eventLabel("sun.max.fill", day.times.solarNoon, fallback: "—")
                    Spacer()
                    eventLabel("sunset.fill", day.times.sunset, fallback: "—")
                }
                .padding(.horizontal, 4)
            }
            HStack(spacing: 8) {
                Button {
                    clock.returnToNow()
                } label: {
                    Label("Şimdi", systemImage: "clock.arrow.circlepath")
                        .frame(maxWidth: .infinity)
                }
                .disabled(clock.isLive)

                Button {
                    clock.toggleDemo()
                } label: {
                    Label(clock.isDemo ? "Durdur" : "Günü oynat",
                          systemImage: clock.isDemo ? "pause.fill" : "play.fill")
                        .frame(maxWidth: .infinity)
                }

                Button {
                    showCalendar.toggle()
                } label: {
                    Image(systemName: "calendar")
                }
                .help("Başka bir gün")
                .popover(isPresented: $showCalendar, arrowEdge: .bottom) { calendarPopover }
            }
            .controlSize(.regular)
            .buttonStyle(.bordered)
        }
    }

    /// Calendar + special days, opened from the small calendar button (keeps the panel short).
    private var calendarPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            DatePicker("", selection: dateBinding, displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.graphical)
                .environment(\.timeZone, tz)
            Divider()
            Text("Özel günler").font(.caption).foregroundStyle(.secondary)
            ForEach([("İlkbahar ekinoksu", 3, 20, "20 Mart"), ("Yaz gündönümü", 6, 21, "21 Haziran"),
                     ("Sonbahar ekinoksu", 9, 23, "23 Eylül"), ("Kış gündönümü", 12, 21, "21 Aralık")], id: \.0) { item in
                Button {
                    jump(month: item.1, day: item.2)
                } label: {
                    HStack {
                        Text(item.0)
                        Spacer()
                        Text(item.3).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .font(.system(size: 12))
        .padding(14)
        .frame(width: 250)
    }

    /// Picking a date keeps the shown time of day.
    private var dateBinding: Binding<Date> {
        Binding(get: { clock.displayDate }, set: { newDay in
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = tz
            let t = cal.dateComponents([.hour, .minute, .second], from: clock.displayDate)
            var d = cal.dateComponents([.year, .month, .day], from: newDay)
            d.hour = t.hour; d.minute = t.minute; d.second = t.second
            if let date = cal.date(from: d) { clock.scrub(to: date) }
        })
    }

    private func jump(month: Int, day: Int) {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let year = cal.component(.year, from: clock.displayDate)
        if let target = cal.date(from: DateComponents(year: year, month: month, day: day)) {
            dateBinding.wrappedValue = target
        }
    }

    private func eventLabel(_ symbol: String, _ date: Date?, fallback: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .symbolRenderingMode(.multicolor)
                .font(.system(size: 11))
            Text(date.map { SkyText.time($0, tz: tz) } ?? fallback)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Info row

    private var infoRow: some View {
        let day = clock.day
        let moon = clock.snapshot?.moon
        let next = day?.nextEventText(after: clock.displayDate) ?? "—"
        let (nextTitle, nextValue) = splitEvent(next)
        return HStack(spacing: 8) {
            InfoTile(symbol: "hourglass", title: nextTitle, value: nextValue)
            InfoTile(symbol: "sun.max", title: "Gün uzunluğu",
                     value: day?.dayLength.map(SkyText.duration)
                        ?? (day?.isPolarDay == true ? "24 sa" : (day?.isPolarNight == true ? "0 dk" : "—")))
            InfoTile(symbol: moon.map { SkyText.moonPhaseSymbol($0.phase) } ?? "moon",
                     title: moon.map { SkyText.moonPhaseName($0.phase) } ?? "Ay",
                     value: moon.map { "%\(Int(($0.illumination * 100).rounded()))" } ?? "—")
        }
    }

    /// "Gün batımına 1 sa 12 dk" → ("Gün batımına", "1 sa 12 dk")
    private func splitEvent(_ s: String) -> (String, String) {
        for prefix in ["Gün doğumuna", "Gün batımına", "Altın saate"] where s.hasPrefix(prefix) {
            return (prefix, String(s.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces))
        }
        return ("Sıradaki", s)
    }

    // MARK: Görünüm

    private var appearanceTab: some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionTitle("Tema")
            HStack(spacing: 8) {
                ForEach(SkyTheme.allCases, id: \.self) { theme in
                    ThemeChip(theme: theme, selected: settings.render.theme == theme) {
                        settings.render.theme = theme
                    }
                }
            }

            SectionTitle("Ufuk")
            HStack(spacing: 6) {
                ForEach(HorizonStyle.allCases, id: \.self) { h in
                    HorizonChip(horizon: h, selected: settings.render.horizon == h) {
                        settings.render.horizon = h
                    }
                }
            }

            SectionTitle("Gökyüzü")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                ToggleChip(symbol: "sparkles", title: "Yıldızlar", isOn: $settings.render.showStars)
                ToggleChip(symbol: "sparkle", title: "Parıldama", isOn: $settings.render.twinkle)
                    .disabled(!settings.render.showStars)
                ToggleChip(symbol: "point.3.connected.trianglepath.dotted", title: "Takımyıldızları",
                           isOn: $settings.render.showConstellations)
                    .disabled(!settings.render.showStars)
                ToggleChip(symbol: "aqi.medium", title: "Samanyolu", isOn: $settings.render.showMilkyWay)
                ToggleChip(symbol: "moon.fill", title: "Ay", isOn: $settings.render.showMoon)
                ToggleChip(symbol: "smallcircle.filled.circle", title: "Gezegenler", isOn: $settings.render.showPlanets)
                ToggleChip(symbol: "wand.and.stars", title: "Kayan yıldızlar", isOn: $settings.render.shootingStars)
                ToggleChip(symbol: "cloud.sun.fill", title: "Canlı hava", isOn: $settings.render.showWeather)
                ToggleChip(symbol: "cloud.fill", title: "Süs bulutları", isOn: $settings.render.decorClouds)
                ToggleChip(symbol: "circle.lefthalf.filled", title: "Karanlık mod", isOn: $settings.render.followDarkMode)
            }

            VStack(spacing: 1) {
                SliderRow(symbol: "sun.max.fill", title: "Güneş parıltısı", value: $settings.render.sunGlow, range: 0...2)
                SliderRow(symbol: "star.fill", title: "Yıldız parlaklığı", value: $settings.render.starBrightness, range: 0...2)
                SliderRow(symbol: "sun.haze.fill", title: "Gündüz tonu", value: $settings.render.dayDepth, range: 0...1)
                SliderRow(symbol: "moon.haze.fill", title: "Gece karartma", value: $settings.render.nightDim, range: 0...1)
            }
            .padding(.top, 2)
        }
    }

    // MARK: Ses

    private var soundTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(isOn: $settings.soundEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ortam sesi")
                    Text("Gündüz rüzgâr, gece cırcır böcekleri; ufuk Deniz ise dalgalar.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)

            HStack(spacing: 10) {
                Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                Slider(value: $settings.soundVolume, in: 0...1)
                Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
            }
            .disabled(!settings.soundEnabled)
            .opacity(settings.soundEnabled ? 1 : 0.5)

            if settings.soundEnabled {
                Label(currentSoundscape, systemImage: "waveform")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var currentSoundscape: String {
        var parts: [String] = []
        if settings.render.horizon == .sea { parts.append("Dalgalar") }
        if sunAlt > -6 { parts.append("Rüzgâr") } else { parts.append("Cırcır böcekleri") }
        return "Şu an: " + parts.joined(separator: " ve ")
    }

    // MARK: Konum

    private var locationTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "mappin.circle.fill")
                    .font(.system(size: 26))
                    .symbolRenderingMode(.multicolor)
                VStack(alignment: .leading, spacing: 2) {
                    Text(settings.location.name).font(.headline)
                    Text(coordinateText(settings.location))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if locator.isLocating { ProgressView().controlSize(.small) }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.6)))

            Toggle(isOn: $settings.autoLocation) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Otomatik")
                    Text("Konumunu bir kez sorar; izin vermek isteğe bağlı.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Şehir ara…", text: $query)
                    .textFieldStyle(.plain)
                    .onSubmit { locator.search(query) }
                if locator.isSearching {
                    ProgressView().controlSize(.small)
                } else if !query.isEmpty {
                    Button { query = ""; locator.clearResults() } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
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

            if let status = locator.statusText {
                Text(status).font(.caption).foregroundStyle(.secondary)
            }

            if settings.location != .istanbul {
                Button("Varsayılana dön (İstanbul)") {
                    settings.autoLocation = false
                    settings.location = .istanbul
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
    }

    private func coordinateText(_ l: GeoLocation) -> String {
        let tr = Locale(identifier: "tr_TR")
        let lat = String(format: "%.2f° %@", locale: tr, abs(l.latitudeDeg), l.latitudeDeg >= 0 ? "K" : "G")
        let lon = String(format: "%.2f° %@", locale: tr, abs(l.longitudeDeg), l.longitudeDeg >= 0 ? "D" : "B")
        return "\(lat) · \(lon) · \(l.timeZoneID)"
    }

    // MARK: Sistem

    private var systemTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            settingToggle("Oturum açılışında başlat", caption: loginItem.message,
                          isOn: Binding(get: { loginItem.isEnabled }, set: { loginItem.set($0) }))
            settingToggle("Ekranlar tek panorama",
                          caption: "Birden çok ekranda gökyüzü kesintisiz uzanır.",
                          isOn: $settings.panorama)
            if NSScreen.screens.count > 1 {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Gökyüzü hangi ekranlarda?").font(.caption).foregroundStyle(.secondary)
                    ForEach(NSScreen.screens.map(\.localizedName), id: \.self) { name in
                        Toggle(name, isOn: Binding(
                            get: { !settings.disabledScreens.contains(name) },
                            set: { on in
                                if on { settings.disabledScreens.remove(name) } else { settings.disabledScreens.insert(name) }
                            }))
                        .toggleStyle(.checkbox)
                    }
                }
            }
            settingToggle("Pil tasarrufu",
                          caption: settings.batterySaver && power.shouldSavePower
                            ? "Şu an etkin: animasyonlar azaltıldı."
                            : "Pilde veya Düşük Güç Modu’nda animasyonları azaltır.",
                          isOn: $settings.batterySaver)
            settingToggle("Duvar kâğıdını ve kilit ekranını eşitle",
                          caption: "10 dakikada bir gerçek duvar kâğıdını günceller. Kapatınca eski duvar kâğıdın geri gelir.",
                          isOn: $settings.wallpaperSync)
        }
    }

    private func settingToggle(_ title: String, caption: String?, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let caption { Text(caption).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
        }
        .toggleStyle(.switch)
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            Text("Gökyüzü")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
            Spacer()
            Button {
                NSApp.terminate(nil)
            } label: {
                Label("Çık", systemImage: "power")
            }
            .buttonStyle(.borderless)
            .keyboardShortcut("q")
        }
    }
}

// MARK: - Components

private struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .textCase(.uppercase)
            .padding(.bottom, -4)
    }
}

private struct InfoTile: View {
    let symbol: String
    let title: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 10, weight: .semibold))
                Text(title).lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 13, weight: .semibold).monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.6)))
    }
}

private struct ThemeChip: View {
    let theme: SkyTheme
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(LinearGradient(colors: PhaseStyle.themeSwatch(theme), startPoint: .top, endPoint: .bottom))
                    .frame(height: 24)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: selected ? 2 : 1)
                    )
                Text(PhaseStyle.themeName(theme))
                    .font(.system(size: 11, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? .primary : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct HorizonChip: View {
    let horizon: HorizonStyle
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: PhaseStyle.horizonSymbol(horizon))
                    .font(.system(size: 14))
                    .frame(height: 18)
                Text(PhaseStyle.horizonName(horizon))
                    .font(.system(size: 10, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .foregroundStyle(selected ? Color.accentColor : Color.secondary)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ToggleChip: View {
    let symbol: String
    let title: String
    @Binding var isOn: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Button { isOn.toggle() } label: {
            HStack(spacing: 7) {
                Image(systemName: symbol)
                    .font(.system(size: 12))
                    .frame(width: 16)
                Text(title).font(.system(size: 12)).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 12))
                    .foregroundStyle(isOn ? Color.accentColor : Color.secondary.opacity(0.6))
            }
            .padding(.horizontal, 9).padding(.vertical, 4)
            .foregroundStyle(isOn ? Color.primary : Color.secondary)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isOn ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.05))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityValue(isOn ? "Açık" : "Kapalı")
    }
}

private struct SliderRow: View {
    let symbol: String
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 16)
            Text(title).font(.system(size: 12)).frame(width: 108, alignment: .leading)
            Slider(value: $value, in: range).controlSize(.small)
            Text("%\(Int((value * 100).rounded()))")
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 38, alignment: .trailing)
        }
    }
}

private struct RowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(configuration.isPressed ? 0.12 : 0.05))
            )
    }
}

// MARK: - Style tables

enum PhaseStyle {
    static func gradient(_ phase: DayPhase, isMorning: Bool) -> LinearGradient {
        let colors: [Color]
        switch phase {
        case .night: colors = [Color(red: 0.06, green: 0.08, blue: 0.22), Color(red: 0.15, green: 0.12, blue: 0.35)]
        case .astronomicalTwilight, .nauticalTwilight:
            colors = [Color(red: 0.12, green: 0.15, blue: 0.38), Color(red: 0.33, green: 0.27, blue: 0.55)]
        case .civilTwilight: colors = [Color(red: 0.25, green: 0.33, blue: 0.68), Color(red: 0.75, green: 0.50, blue: 0.62)]
        case .goldenHour: colors = isMorning
            ? [Color(red: 0.98, green: 0.62, blue: 0.45), Color(red: 1.0, green: 0.82, blue: 0.48)]
            : [Color(red: 0.93, green: 0.45, blue: 0.40), Color(red: 1.0, green: 0.70, blue: 0.35)]
        case .day: colors = [Color(red: 0.25, green: 0.56, blue: 0.95), Color(red: 0.50, green: 0.78, blue: 1.0)]
        }
        return LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func themeName(_ t: SkyTheme) -> String {
        switch t {
        case .natural: return "Doğal"
        case .pastel: return "Pastel"
        case .vivid: return "Canlı"
        case .mono: return "Sade"
        }
    }

    static func themeSwatch(_ t: SkyTheme) -> [Color] {
        switch t {
        case .natural: return [Color(red: 0.22, green: 0.42, blue: 0.80), Color(red: 0.60, green: 0.72, blue: 0.92), Color(red: 0.98, green: 0.78, blue: 0.55)]
        case .pastel: return [Color(red: 0.70, green: 0.74, blue: 0.92), Color(red: 0.93, green: 0.82, blue: 0.88), Color(red: 1.0, green: 0.90, blue: 0.82)]
        case .vivid: return [Color(red: 0.20, green: 0.14, blue: 0.55), Color(red: 0.90, green: 0.30, blue: 0.45), Color(red: 1.0, green: 0.65, blue: 0.20)]
        case .mono: return [Color(red: 0.30, green: 0.34, blue: 0.40), Color(red: 0.58, green: 0.61, blue: 0.66), Color(red: 0.82, green: 0.83, blue: 0.85)]
        }
    }

    static func horizonName(_ h: HorizonStyle) -> String {
        switch h {
        case .none: return "Yok"
        case .hills: return "Tepeler"
        case .mountains: return "Dağlar"
        case .sea: return "Deniz"
        case .city: return "Şehir"
        }
    }

    static func horizonSymbol(_ h: HorizonStyle) -> String {
        switch h {
        case .none: return "circle.slash"
        case .hills: return "leaf"
        case .mountains: return "mountain.2"
        case .sea: return "water.waves"
        case .city: return "building.2"
        }
    }
}
