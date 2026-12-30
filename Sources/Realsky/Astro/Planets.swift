// Realsky — planets from JPL approximate Keplerian elements (Standish, Table 1, 1800–2050 AD),
// J2000 ecliptic. Magnitudes: Mallama & Hilton (2018) for Mercury–Jupiter, Meeus ch. 41 for Saturn (with rings).

import Foundation
import simd

extension Astronomy {

    struct OrbitalElements {
        // value, rate per Julian century: a (AU), e, I (°), L (°), ϖ (°), Ω (°)
        var a: Double, aDot: Double, e: Double, eDot: Double, i: Double, iDot: Double
        var l: Double, lDot: Double, peri: Double, periDot: Double, node: Double, nodeDot: Double

        /// Heliocentric position, J2000 ecliptic, AU.
        func position(t: Double) -> SIMD3<Double> {
            let a = self.a + aDot * t, e = self.e + eDot * t
            let inc = (i + iDot * t) * deg
            let lon = l + lDot * t, w = peri + periDot * t, om = node + nodeDot * t
            let argPeri = (w - om) * deg, omega = om * deg
            let m = wrap180(lon - w) * deg
            var ea = m + e * sin(m)
            for _ in 0..<6 { ea -= (ea - e * sin(ea) - m) / (1 - e * cos(ea)) }
            let xp = a * (cos(ea) - e), yp = a * sqrt(1 - e * e) * sin(ea)
            let cw = cos(argPeri), sw = sin(argPeri), co = cos(omega), so = sin(omega), ci = cos(inc), si = sin(inc)
            return SIMD3((cw * co - sw * so * ci) * xp + (-sw * co - cw * so * ci) * yp,
                         (cw * so + sw * co * ci) * xp + (-sw * so + cw * co * ci) * yp,
                         (sw * si) * xp + (cw * si) * yp)
        }
    }

    struct PlanetModel {
        var name: String
        var elements: OrbitalElements
        var color: SIMD3<Float>
        var magnitude: (_ r: Double, _ delta: Double, _ phaseDeg: Double, _ ringSinB: Double) -> Double
    }

    static let earthElements = OrbitalElements(
        a: 1.00000261, aDot: 0.00000562, e: 0.01671123, eDot: -0.00004392, i: -0.00001531, iDot: -0.01294668,
        l: 100.46457166, lDot: 35999.37244981, peri: 102.93768193, periDot: 0.32327364, node: 0, nodeDot: 0)

    static let planetModels: [PlanetModel] = [
        PlanetModel(name: "Merkür",
                    elements: OrbitalElements(a: 0.38709927, aDot: 0.00000037, e: 0.20563593, eDot: 0.00001906,
                                              i: 7.00497902, iDot: -0.00594749, l: 252.25032350, lDot: 149472.67411175,
                                              peri: 77.45779628, periDot: 0.16047689, node: 48.33076593, nodeDot: -0.12534081),
                    color: SIMD3(0.62, 0.55, 0.48),
                    magnitude: { r, d, i, _ in
                        5 * log10(r * d) - 0.613 + i * (6.3280e-2 + i * (-1.6336e-3 + i * (3.3644e-5
                            + i * (-3.4265e-7 + i * (1.6893e-9 - i * 3.0334e-12))))) }),
        PlanetModel(name: "Venüs",
                    elements: OrbitalElements(a: 0.72333566, aDot: 0.00000390, e: 0.00677672, eDot: -0.00004107,
                                              i: 3.39467605, iDot: -0.00078890, l: 181.97909950, lDot: 58517.81538729,
                                              peri: 131.60246718, periDot: 0.00268329, node: 76.67984255, nodeDot: -0.27769418),
                    color: SIMD3(1.0, 0.93, 0.78),
                    magnitude: { r, d, i, _ in
                        5 * log10(r * d) - 4.384 + i * (-1.044e-3 + i * (3.687e-4 + i * (-2.814e-6 + i * 8.938e-9))) }),
        PlanetModel(name: "Mars",
                    elements: OrbitalElements(a: 1.52371034, aDot: 0.00001847, e: 0.09339410, eDot: 0.00007882,
                                              i: 1.84969142, iDot: -0.00813131, l: -4.55343205, lDot: 19140.30268499,
                                              peri: -23.94362959, periDot: 0.44441088, node: 49.55953891, nodeDot: -0.29257343),
                    color: SIMD3(1.0, 0.42, 0.20),
                    magnitude: { r, d, i, _ in 5 * log10(r * d) - 1.601 + 2.267e-2 * i - 1.302e-4 * i * i }),
        PlanetModel(name: "Jüpiter",
                    elements: OrbitalElements(a: 5.20288700, aDot: -0.00011607, e: 0.04838624, eDot: -0.00013253,
                                              i: 1.30439695, iDot: -0.00183714, l: 34.39644051, lDot: 3034.74612775,
                                              peri: 14.72847983, periDot: 0.21252668, node: 100.47390909, nodeDot: 0.20469106),
                    color: SIMD3(1.0, 0.86, 0.66),
                    magnitude: { r, d, i, _ in 5 * log10(r * d) - 9.395 - 3.7e-4 * i + 6.16e-4 * i * i }),
        PlanetModel(name: "Satürn",
                    elements: OrbitalElements(a: 9.53667594, aDot: -0.00125060, e: 0.05386179, eDot: -0.00050991,
                                              i: 2.48599187, iDot: 0.00193609, l: 49.95424423, lDot: 1222.49362201,
                                              peri: 92.59887831, periDot: -0.41897216, node: 113.66242448, nodeDot: -0.28867794),
                    color: SIMD3(0.96, 0.80, 0.52),
                    magnitude: { r, d, i, sb in -8.88 + 5 * log10(r * d) + 0.044 * i - 2.60 * abs(sb) + 1.25 * sb * sb })
    ]

    /// Saturn's ring-plane pole, J2000 equatorial.
    static let saturnPole = unitVector(raDeg: 40.589, decDeg: 83.537)
    static let j2000Obliquity = 23.43928 * deg

    /// Geocentric J2000 equatorial positions (AU) plus heliocentric/geocentric distances.
    static func planetInfos(t: Double, frame: LocalFrame) -> [PlanetInfo] {
        let earth = earthElements.position(t: t)
        let rEarth = simd_length(earth)
        return planetModels.map { p in
            let helio = p.elements.position(t: t)
            // One light-time iteration (planet position when the light left it).
            var geo = helio - earth
            let lightDays = simd_length(geo) * 0.0057755183
            geo = p.elements.position(t: t - lightDays / 36525) - earth
            let r = simd_length(helio), delta = simd_length(geo)
            let phase = acos(clamp((r * r + delta * delta - rEarth * rEarth) / (2 * r * delta))) / deg
            let eq = eclipticToEquatorial(geo, obliquity: j2000Obliquity)
            let ringSinB = p.name == "Satürn" ? simd_dot(saturnPole, -eq / delta) : 0
            return PlanetInfo(name: p.name, position: horizontal(frame.fromJ2000 * eq, refract: true),
                              magnitude: p.magnitude(r, delta, phase, ringSinB), color: p.color)
        }
    }
}
