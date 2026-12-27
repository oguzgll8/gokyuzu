// Gökyüzü — menu bar popover panel (SwiftUI): header, day timeline and the tabs.
//
// The clock ticks 20 times a second during "Günü oynat". Only the small views that show the time
// observe it; the panel itself and the tabs do not.

import SwiftUI
import AppKit

struct MenuPanel: View {
    @ObservedObject var settings: SettingsStore
    let clock: SkyClock
    let locator: LocationService
    let power: PowerMonitor
    let loginItem: LoginItem
    let weather: WeatherService
    var saveFrame: () -> Void

    enum Tab: CaseIterable {
        case look, sky, sound, location, system

        var title: String {
            switch self {
            case .look: return L("Görünüm", "Look")
            case .sky: return L("Gökyüzü", "Sky")
            case .sound: return L("Ses", "Sound")
            case .location: return L("Konum", "Location")
            case .system: return L("Sistem", "System")
            }
        }
    }

    @State private var tab: Tab = .look
    @State private var tabHeight: CGFloat = 300
    @StateObject private var events = SkyEventList()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let width: CGFloat = 368
    static let margin: CGFloat = 16
    /// Height of everything except the tab content, plus the popover's arrow and shadow.
    private static let fixedHeight: CGFloat = 414

    /// AppKit squeezes a popover taller than the space between menu bar and Dock and cuts off its top,
    /// so longer tabs scroll instead.
    private static var maxTabHeight: CGFloat {
        let room = NSScreen.screens.map { $0.visibleFrame.height }.min() ?? 800
        return max(200, room - fixedHeight)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            PanelHeader(clock: clock, location: settings.location, autoLocation: settings.autoLocation)
            TimelineSection(clock: clock, location: settings.location, saveFrame: saveFrame)
            InfoRow(clock: clock)
            Picker(L("Bölüm", "Section"), selection: $tab) {
                ForEach(Tab.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            ScrollView {
                tabContent
                    .padding(.horizontal, Self.margin)
                    .padding(.vertical, 2)
                    .frame(width: Self.width)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tabHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: min(tabHeight, Self.maxTabHeight))
            .padding(.horizontal, -Self.margin)
            .id(tab)
            .transition(.opacity)

            Divider().opacity(0.5)
            footer
        }
        .padding(Self.margin)
        .frame(width: Self.width)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: tab)
        // A new language rebuilds every text at once; the chosen tab stays.
        .id(settings.language)
        .environment(\.locale, Lang.locale)
    }

    @ViewBuilder
    private var tabContent: some View {
        switch tab {
        case .look: LookTab(settings: settings)
        case .sky: SkyTab(settings: settings, clock: clock, weather: weather, events: events)
        case .sound: SoundTab(settings: settings, clock: clock, weather: weather)
        case .location: LocationTab(settings: settings, locator: locator)
        case .system: SystemTab(settings: settings, power: power, loginItem: loginItem)
        }
    }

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
                Label(L("Çık", "Quit"), systemImage: "power")
            }
            .buttonStyle(.borderless)
            .keyboardShortcut("q")
        }
    }
}

// MARK: - Header

private struct PanelHeader: View {
    @ObservedObject var clock: SkyClock
    let location: GeoLocation
    let autoLocation: Bool

    var body: some View {
        let snap = clock.snapshot
        let phase = snap?.phase ?? .day
        let morning = snap?.isMorning ?? true
        let tz = location.timeZone
        HStack(alignment: .center, spacing: 12) {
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
                Text(SkyText.phaseName(phase, isMorning: morning, sunAltitudeDeg: clock.sunAltitudeDeg))
                    .font(.system(size: 17, weight: .semibold))
                HStack(spacing: 4) {
                    Image(systemName: autoLocation ? "location.fill" : "mappin.and.ellipse")
                        .font(.system(size: 10))
                    Text(location.displayName)
                    Text("·")
                    Text(SkyText.dayTitle(clock.displayDate, tz: tz)).layoutPriority(1)
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 3) {
                Text(SkyText.time(clock.displayDate, tz: tz))
                    .font(.system(size: 24, weight: .medium, design: .rounded).monospacedDigit())
                    .lineLimit(1)
                    .fixedSize()
                if !clock.isLive {
                    Text(clock.isDemo ? L("Oynatılıyor", "Playing") : L("Önizleme", "Preview"))
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(Color.accentColor.opacity(0.18)))
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
        .frame(height: 48)      // room for the badge, so the panel does not jump when a preview starts
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Timeline

private struct TimelineSection: View {
    @ObservedObject var clock: SkyClock
    let location: GeoLocation
    let saveFrame: () -> Void
    @State private var showCalendar = false

    var body: some View {
        VStack(spacing: 6) {
            if let day = clock.day {
                SolarTimeline(day: day,
                              displayDate: clock.displayDate,
                              sunAltitudeDeg: clock.sunAltitudeDeg,
                              isLive: clock.isLive,
                              location: location,
                              onScrubBegin: { clock.beginScrub() },
                              onScrub: { clock.scrub(to: $0) },
                              onScrubEnd: { clock.endScrub() })
                HStack(spacing: 0) {
                    eventLabel("sunrise.fill", L("Gün doğumu", "Sunrise"), day.times.sunrise)
                    Spacer()
                    eventLabel("sun.max.fill", L("Güneş tepede", "Solar noon"), day.times.solarNoon)
                    Spacer()
                    eventLabel("sunset.fill", L("Gün batımı", "Sunset"), day.times.sunset)
                }
                .padding(.horizontal, 4)
            }
            HStack(spacing: 8) {
                Button {
                    clock.returnToNow()
                } label: {
                    Label(L("Şimdi", "Now"), systemImage: "clock.arrow.circlepath")
                        .frame(maxWidth: .infinity)
                }
                .disabled(clock.isLive)

                Button {
                    clock.toggleDemo()
                } label: {
                    Label(clock.isDemo ? L("Durdur", "Stop") : L("Günü oynat", "Play the day"),
                          systemImage: clock.isDemo ? "stop.fill" : "play.fill")
                        .frame(maxWidth: .infinity)
                }

                iconButton("calendar", L("Başka bir güne git", "Go to another day")) { showCalendar.toggle() }
                    .popover(isPresented: $showCalendar, arrowEdge: .bottom) {
                        CalendarPopover(clock: clock, tz: location.timeZone)
                    }
                iconButton("camera", L("Kareyi kaydet", "Save this frame"), action: saveFrame)
            }
            .buttonStyle(.bordered)
        }
    }

    private func iconButton(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 16) }
            .help(title)
            .accessibilityLabel(title)
    }

    private func eventLabel(_ symbol: String, _ name: String, _ date: Date?) -> some View {
        let time = date.map { SkyText.time($0, tz: location.timeZone) } ?? "—"
        return HStack(spacing: 4) {
            Image(systemName: symbol)
                .foregroundStyle(.orange)
                .font(.system(size: 11))
            Text(time)
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .help(name)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(time)
    }
}

/// Calendar + special days, opened from the small calendar button (keeps the panel short).
private struct CalendarPopover: View {
    let clock: SkyClock
    let tz: TimeZone
    @State private var date = Date()

    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        return cal
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            DatePicker(L("Gün", "Day"), selection: Binding(get: { date }, set: show), displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.graphical)
                .environment(\.timeZone, tz)
            Divider()
            SectionTitle(L("Özel günler", "Special days"))
            ForEach([(L("İlkbahar ekinoksu", "Spring equinox"), 3, 20), (L("Yaz gündönümü", "Summer solstice"), 6, 21),
                     (L("Sonbahar ekinoksu", "Autumn equinox"), 9, 23), (L("Kış gündönümü", "Winter solstice"), 12, 21)], id: \.1) { name, month, day in
                if let target = calendar.date(from: DateComponents(year: calendar.component(.year, from: date), month: month, day: day)) {
                    Button { show(target) } label: {
                        HStack {
                            Text(name)
                            Spacer()
                            Text(SkyText.formatter("dMMMM", tz: tz).string(from: target)).foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .font(.system(size: 12))
        .padding(14)
        .frame(width: 250)
        .onAppear { date = clock.displayDate }
    }

    /// Picking a date keeps the shown time of day.
    private func show(_ newDay: Date) {
        let t = calendar.dateComponents([.hour, .minute, .second], from: clock.displayDate)
        var d = calendar.dateComponents([.year, .month, .day], from: newDay)
        d.hour = t.hour; d.minute = t.minute; d.second = t.second
        guard let target = calendar.date(from: d) else { return }
        date = target
        clock.preview(target)
    }
}

extension SkyClock {
    var sunAltitudeDeg: Double { (snapshot?.sun.altitude ?? 0) * 180 / .pi }

    /// Jump to a moment; a running "Günü oynat" stops first, otherwise it would overwrite the jump.
    func preview(_ date: Date) {
        beginScrub()
        scrub(to: date)
        endScrub()
    }
}

// MARK: - Info row

private struct InfoRow: View {
    @ObservedObject var clock: SkyClock

    var body: some View {
        let day = clock.day
        let moon = clock.snapshot?.moon
        let next = day?.nextEvent(after: clock.displayDate) ?? (L("Sıradaki", "Next"), "—")
        HStack(spacing: 8) {
            InfoTile(symbol: "hourglass", title: next.0, value: next.1)
            InfoTile(symbol: "sun.max", title: L("Gün uzunluğu", "Day length"),
                     value: day?.dayLength.map(SkyText.duration)
                        ?? (day?.isPolarDay == true ? SkyText.duration(86400) : (day?.isPolarNight == true ? L("0 dk", "0 min") : "—")))
            InfoTile(symbol: moon.map { SkyText.moonPhaseSymbol($0.phase) } ?? "moon",
                     title: moon.map { SkyText.moonPhaseName($0.phase) } ?? L("Ay", "Moon"),
                     value: moon.map { SkyText.percent($0.illumination) } ?? "—")
        }
    }
}
