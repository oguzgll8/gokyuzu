// Realsky — small building blocks of the panel: chips, rows, tiles and their colors.

import SwiftUI
import AppKit

struct SectionTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }
}

struct InfoTile: View {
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
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 9).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.6)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

/// Built-in look: a picture-like swatch with its symbol.
struct PresetChip: View {
    let preset: BuiltInLook
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(LinearGradient(colors: PhaseStyle.themeSwatch(preset.look.theme), startPoint: .top, endPoint: .bottom))
                    .overlay {
                        Image(systemName: preset.symbol)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                    }
                    .frame(height: 34)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: selected ? 2 : 1)
                    )
                Text(preset.name)
                    .font(.system(size: 11, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? .primary : .secondary)
                    .lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .help(preset.help)
        .accessibilityHint(preset.help)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct ThemeChip: View {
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

struct HorizonChip: View {
    let horizon: HorizonStyle
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: PhaseStyle.horizonSymbol(horizon))
                    .font(.system(size: 14))
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    .frame(height: 18)
                Text(PhaseStyle.horizonName(horizon))
                    .font(.system(size: 10, weight: selected ? .semibold : .regular))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .foregroundStyle(selected ? Color.primary : Color.secondary)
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

struct ToggleChip: View {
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
                Text(title).font(.system(size: 12)).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 12))
                    .foregroundStyle(isOn ? Color.accentColor : Color.secondary.opacity(0.6))
            }
            .padding(.horizontal, 9).padding(.vertical, 6)
            .foregroundStyle(isOn ? Color.primary : Color.secondary)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isOn ? Color.accentColor.opacity(0.12) : Color.primary.opacity(0.05))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(isEnabled ? 1 : 0.45)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? L("Açık", "On") : L("Kapalı", "Off"))
        .accessibilityAddTraits(.isToggle)
    }
}

/// Switch on the right edge, title and explanation on the left.
struct SwitchRow: View {
    let title: String
    var caption: String?
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let caption { Caption(caption) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .accessibilityLabel(title)
        .accessibilityHint(caption ?? "")
    }
}

struct Caption: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Slider with its value; a small arrow brings the default back once the value differs from it.
struct SliderRow: View {
    let symbol: String
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let standard: Double

    private var changed: Bool { abs(value - standard) > 0.004 }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .frame(width: 16)
                .accessibilityHidden(true)
            Text(title).font(.system(size: 12)).lineLimit(1).frame(width: 104, alignment: .leading)
                .accessibilityHidden(true)
            Slider(value: $value, in: range).controlSize(.small)
                .accessibilityLabel(title)
                .accessibilityValue(SkyText.percent(value))
            Text(SkyText.percent(value))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 36, alignment: .trailing)
                .accessibilityHidden(true)
            Button { value = standard } label: {
                Image(systemName: "arrow.uturn.backward").font(.system(size: 10, weight: .semibold))
                    .frame(width: 16, height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .opacity(changed ? 1 : 0)
            .disabled(!changed)
            .help(L("Varsayılana döndür", "Reset to default") + " (" + SkyText.percent(standard) + ")")
            .accessibilityLabel(L("\(title): varsayılana döndür", "Reset \(title.lowercased()) to default"))
            .accessibilityHidden(!changed)
        }
    }
}

struct RowButtonStyle: ButtonStyle {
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
        case .natural: return L("Doğal", "Natural")
        case .pastel: return L("Pastel", "Pastel")
        case .vivid: return L("Canlı", "Vivid")
        case .mono: return L("Sade", "Muted")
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
        case .none: return L("Yok", "None")
        case .hills: return L("Tepeler", "Hills")
        case .mountains: return L("Dağlar", "Mountains")
        case .sea: return L("Deniz", "Sea")
        case .city: return L("Şehir", "City")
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
