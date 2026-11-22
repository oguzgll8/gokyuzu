// Gökyüzü — solar timeline: sun altitude across the local day, draggable sun knob to scrub.

import SwiftUI
import AppKit

struct SolarTimeline: View {
    let day: DayInfo
    let displayDate: Date
    let sunAltitudeDeg: Double
    let isLive: Bool
    let location: GeoLocation
    var onScrubBegin: () -> Void
    var onScrub: (Date) -> Void
    var onScrubEnd: () -> Void

    @State private var dragging = false
    @State private var lastSnap: Double?

    private let inset: CGFloat = 10
    private let topPad: CGFloat = 8
    private let bottomPad: CGFloat = 20
    private let horizonFraction: CGFloat = 0.6

    var body: some View {
        GeometryReader { geo in
            Canvas { ctx, size in draw(ctx: &ctx, size: size) }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            if !dragging { dragging = true; onScrubBegin() }
                            onScrub(snappedDate(forX: value.location.x, plotWidth: max(1, geo.size.width - inset * 2)))
                        }
                        .onEnded { _ in
                            dragging = false
                            lastSnap = nil
                            onScrubEnd()
                        }
                )
        }
        .frame(height: 112)
        .accessibilityElement()
        .accessibilityLabel("Güneş zaman çizelgesi")
        .accessibilityValue(SkyText.time(displayDate, tz: day.timeZone))
        .accessibilityAdjustableAction { direction in
            let step: TimeInterval = direction == .increment ? 900 : -900
            onScrubBegin()
            onScrub(displayDate.addingTimeInterval(step))
            onScrubEnd()
        }
    }

    // MARK: Geometry

    private var maxAlt: Double { max(day.samples.max() ?? 15, 15) }
    private var minAlt: Double { min(day.samples.min() ?? -15, -15) }

    private func y(_ alt: Double, height: CGFloat) -> CGFloat {
        let plotTop = topPad, plotBottom = height - bottomPad
        let horizon = plotTop + (plotBottom - plotTop) * horizonFraction
        if alt >= 0 {
            return horizon - CGFloat(alt / maxAlt) * (horizon - plotTop - 6)
        }
        return horizon + CGFloat(alt / minAlt) * (plotBottom - horizon - 4)
    }

    private func x(_ fraction: Double, width: CGFloat) -> CGFloat {
        inset + CGFloat(fraction) * (width - inset * 2)
    }

    private func snappedDate(forX px: CGFloat, plotWidth w: CGFloat) -> Date {
        var f = Double((px - inset) / w)
        f = min(1, max(0, f))
        // Magnetic points: now, sunrise, solar noon, sunset.
        var magnets: [Double] = [day.fraction(of: day.times.solarNoon)]
        let now = Date()
        if now >= day.start && now < day.end { magnets.append(day.fraction(of: now)) }
        if let r = day.times.sunrise { magnets.append(day.fraction(of: r)) }
        if let s = day.times.sunset { magnets.append(day.fraction(of: s)) }
        if let m = magnets.min(by: { abs($0 - f) < abs($1 - f) }), abs(m - f) < 0.008 {
            if lastSnap != m {
                NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
                lastSnap = m
            }
            f = m
        } else {
            lastSnap = nil
        }
        return day.date(atFraction: min(f, 0.99999))
    }

    // MARK: Drawing

    private static let night = Color(red: 0.05, green: 0.07, blue: 0.17)
    private static let twilight = Color(red: 0.20, green: 0.22, blue: 0.45)
    private static let blue = Color(red: 0.32, green: 0.40, blue: 0.72)
    private static let golden = Color(red: 0.93, green: 0.58, blue: 0.38)
    private static let dayBlue = Color(red: 0.40, green: 0.66, blue: 0.93)
    static let sunYellow = Color(red: 1.0, green: 0.82, blue: 0.40)
    static let amber = Color(red: 1.0, green: 0.66, blue: 0.30)

    private static func skyColor(_ alt: Double) -> Color {
        switch alt {
        case ..<(-18): return night
        case ..<(-12): return night.mix(twilight, (alt + 18) / 6)
        case ..<(-6): return twilight.mix(blue, (alt + 12) / 6)
        case ..<(-0.833): return blue.mix(golden, (alt + 6) / 5.2)
        case ..<6: return golden.mix(dayBlue, (alt + 0.833) / 6.8)
        default: return dayBlue
        }
    }

    private func draw(ctx: inout GraphicsContext, size: CGSize) {
        let w = size.width, h = size.height
        let plotBottom = h - bottomPad
        let horizonY = y(0, height: h)
        let bgRect = CGRect(x: 0, y: 0, width: w, height: plotBottom + 2)
        let bg = Path(roundedRect: bgRect, cornerRadius: 12, style: .continuous)

        // Sky band: color of the sky through the day.
        let stride = 4
        var stops: [Gradient.Stop] = []
        for i in Swift.stride(from: 0, to: day.samples.count, by: stride) {
            let f = Double(i) / Double(day.samples.count - 1)
            stops.append(.init(color: Self.skyColor(day.samples[i]), location: f))
        }
        stops.append(.init(color: Self.skyColor(day.samples.last ?? -20), location: 1))
        ctx.fill(bg, with: .linearGradient(Gradient(stops: stops),
                                          startPoint: CGPoint(x: inset, y: 0),
                                          endPoint: CGPoint(x: w - inset, y: 0)))
        // Below the horizon is the "ground": darker.
        var ground = ctx
        ground.clip(to: bg)
        ground.fill(Path(CGRect(x: 0, y: horizonY, width: w, height: plotBottom + 2 - horizonY)),
                    with: .color(.black.opacity(0.38)))
        // Soft top highlight.
        ground.fill(Path(CGRect(x: 0, y: 0, width: w, height: horizonY)),
                    with: .linearGradient(Gradient(colors: [.white.opacity(0.10), .clear]),
                                          startPoint: .zero, endPoint: CGPoint(x: 0, y: horizonY)))

        // Hour grid.
        for hour in [6, 12, 18] {
            let px = x(Double(hour) / 24, width: w)
            var p = Path(); p.move(to: CGPoint(x: px, y: topPad)); p.addLine(to: CGPoint(x: px, y: plotBottom))
            ctx.stroke(p, with: .color(.white.opacity(0.07)), lineWidth: 1)
        }

        // Curve.
        var curve = Path()
        for (i, alt) in day.samples.enumerated() {
            let pt = CGPoint(x: x(Double(i) / Double(day.samples.count - 1), width: w), y: y(alt, height: h))
            i == 0 ? curve.move(to: pt) : curve.addLine(to: pt)
        }

        // Daylight fill under the curve, above the horizon.
        var fill = curve
        fill.addLine(to: CGPoint(x: x(1, width: w), y: horizonY))
        fill.addLine(to: CGPoint(x: x(0, width: w), y: horizonY))
        fill.closeSubpath()
        var above = ctx
        above.clip(to: Path(CGRect(x: 0, y: 0, width: w, height: horizonY)))
        above.fill(fill, with: .linearGradient(Gradient(colors: [Self.sunYellow.opacity(0.45), Self.sunYellow.opacity(0.05)]),
                                               startPoint: CGPoint(x: 0, y: y(maxAlt, height: h)),
                                               endPoint: CGPoint(x: 0, y: horizonY)))
        above.stroke(curve, with: .color(.white.opacity(0.92)), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

        // Golden hours on the curve.
        for (a, b) in goldenRanges() {
            var g = ctx
            g.clip(to: Path(CGRect(x: x(a, width: w), y: 0, width: max(1, x(b, width: w) - x(a, width: w)), height: plotBottom)))
            g.stroke(curve, with: .color(Self.amber), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
        }

        var below = ctx
        below.clip(to: Path(CGRect(x: 0, y: horizonY, width: w, height: h - horizonY)))
        below.stroke(curve, with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [3, 3]))

        // Horizon line.
        var hp = Path(); hp.move(to: CGPoint(x: 0, y: horizonY)); hp.addLine(to: CGPoint(x: w, y: horizonY))
        ctx.stroke(hp, with: .color(.white.opacity(0.45)), lineWidth: 1)

        // Solar noon marker.
        let noonX = x(day.fraction(of: day.times.solarNoon), width: w)
        var np = Path(); np.move(to: CGPoint(x: noonX, y: topPad + 2)); np.addLine(to: CGPoint(x: noonX, y: horizonY))
        ctx.stroke(np, with: .color(.white.opacity(0.28)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))

        // Sunrise / sunset ticks on the horizon.
        for d in [day.times.sunrise, day.times.sunset].compactMap({ $0 }) {
            let px = x(day.fraction(of: d), width: w)
            ctx.fill(Path(ellipseIn: CGRect(x: px - 3, y: horizonY - 3, width: 6, height: 6)), with: .color(Self.amber))
        }

        // Real "now" marker when previewing another time.
        let now = Date()
        if !isLive && now >= day.start && now < day.end {
            let px = x(day.fraction(of: now), width: w)
            var p = Path(); p.move(to: CGPoint(x: px, y: topPad)); p.addLine(to: CGPoint(x: px, y: plotBottom))
            ctx.stroke(p, with: .color(.white.opacity(0.55)), style: StrokeStyle(lineWidth: 1, dash: [1, 2]))
            ctx.fill(Path(ellipseIn: CGRect(x: px - 2.5, y: y(Astronomy.sunAltitudeDeg(date: now, location: location), height: h) - 2.5, width: 5, height: 5)),
                     with: .color(.white.opacity(0.8)))
        }

        // Hour labels.
        for hour in [0, 6, 12, 18, 24] {
            let px = x(Double(hour) / 24, width: w)
            let label = Text(String(format: "%02d", hour)).font(.system(size: 9, weight: .medium).monospacedDigit())
                .foregroundColor(.secondary)
            ctx.draw(label, at: CGPoint(x: min(max(px, 9), w - 9), y: h - 8))
        }

        // Knob.
        let kf = day.fraction(of: displayDate)
        let kp = CGPoint(x: x(kf, width: w), y: y(sunAltitudeDeg, height: h))
        let isSunUp = sunAltitudeDeg > -0.833
        let r: CGFloat = dragging ? 10 : 8
        let knobColor = isSunUp ? Self.sunYellow : Color(red: 0.80, green: 0.86, blue: 1.0)
        ctx.fill(Path(ellipseIn: CGRect(x: kp.x - r * 2.2, y: kp.y - r * 2.2, width: r * 4.4, height: r * 4.4)),
                 with: .radialGradient(Gradient(colors: [knobColor.opacity(0.55), knobColor.opacity(0)]),
                                       center: kp, startRadius: r * 0.5, endRadius: r * 2.2))
        var k = ctx
        k.addFilter(.shadow(color: .black.opacity(0.35), radius: 2, y: 1))
        k.fill(Path(ellipseIn: CGRect(x: kp.x - r, y: kp.y - r, width: r * 2, height: r * 2)),
               with: .radialGradient(Gradient(colors: [.white, knobColor]), center: CGPoint(x: kp.x - r * 0.3, y: kp.y - r * 0.3),
                                     startRadius: 0, endRadius: r * 1.3))
        ctx.stroke(Path(ellipseIn: CGRect(x: kp.x - r, y: kp.y - r, width: r * 2, height: r * 2)),
                   with: .color(.white.opacity(0.9)), lineWidth: 1.5)
    }

    private func goldenRanges() -> [(Double, Double)] {
        var out: [(Double, Double)] = []
        let t = day.times
        if let a = t.sunrise ?? t.civilDawn, let b = t.goldenHourMorningEnd, b > a {
            out.append((day.fraction(of: a), day.fraction(of: b)))
        }
        if let a = t.goldenHourEveningStart, let b = t.sunset ?? t.civilDusk, b > a {
            out.append((day.fraction(of: a), day.fraction(of: b)))
        }
        return out
    }
}

extension Color {
    /// Linear mix in sRGB.
    func mix(_ other: Color, _ t: Double) -> Color {
        let t = min(1, max(0, t))
        let a = NSColor(self).usingColorSpace(.sRGB) ?? .black
        let b = NSColor(other).usingColorSpace(.sRGB) ?? .black
        return Color(red: a.redComponent + (b.redComponent - a.redComponent) * t,
                     green: a.greenComponent + (b.greenComponent - a.greenComponent) * t,
                     blue: a.blueComponent + (b.blueComponent - a.blueComponent) * t)
    }
}
