// Gökyüzü — Moon position, phase and illumination (Meeus ch. 47 truncated, ch. 48).

import Foundation
import simd

extension Astronomy {

    /// Meeus table 47.A: D, M, M', F, Σl (1e-6 °), Σr (1e-3 km).
    static let moonLRTerms: [Double] = [
        0, 0, 1, 0, 6288774, -20905355,   2, 0, -1, 0, 1274027, -3699111,
        2, 0, 0, 0, 658314, -2955968,     0, 0, 2, 0, 213618, -569925,
        0, 1, 0, 0, -185116, 48888,       0, 0, 0, 2, -114332, -3149,
        2, 0, -2, 0, 58793, 246158,       2, -1, -1, 0, 57066, -152138,
        2, 0, 1, 0, 53322, -170733,       2, -1, 0, 0, 45758, -204586,
        0, 1, -1, 0, -40923, -129620,     1, 0, 0, 0, -34720, 108743,
        0, 1, 1, 0, -30383, 104755,       2, 0, 0, -2, 15327, 10321,
        0, 0, 1, 2, -12528, 0,            0, 0, 1, -2, 10980, 79661,
        4, 0, -1, 0, 10675, -34782,       0, 0, 3, 0, 10034, -23210,
        4, 0, -2, 0, 8548, -21636,        2, 1, -1, 0, -7888, 24208,
        2, 1, 0, 0, -6766, 30824,         1, 0, -1, 0, -5163, -8379,
        1, 1, 0, 0, 4987, -16675,         2, -1, 1, 0, 4036, -12831,
        2, 0, 2, 0, 3994, -10445,         4, 0, 0, 0, 3861, -11650,
        2, 0, -3, 0, 3665, 14403,         0, 1, -2, 0, -2689, -7003,
        2, 0, -1, 2, -2602, 0,            2, -1, -2, 0, 2390, 10056,
        1, 0, 1, 0, -2348, 6322,          2, -2, 0, 0, 2236, -9884,
        0, 1, 2, 0, -2120, 5751,          0, 2, 0, 0, -2069, 0,
        2, -2, -1, 0, 2048, -4950,        2, 0, 1, -2, -1773, 4130,
        2, 0, 0, 2, -1595, 0,             4, -1, -1, 0, 1215, -3958,
        0, 0, 2, 2, -1110, 0,             3, 0, -1, 0, -892, 3258,
        2, 1, 1, 0, -810, 2616,           4, -1, -2, 0, 759, -1897,
        0, 2, -1, 0, -713, -2117,         2, 2, -1, 0, -700, 2354,
        2, 1, -2, 0, 691, 0,              2, -1, 0, -2, 596, 0,
        4, 0, 1, 0, 549, -1423,           0, 0, 4, 0, 537, -1117,
        4, -1, 0, 0, 520, -1571,          1, 0, -2, 0, -487, -1739,
        2, 1, 0, -2, -399, 0,             0, 0, 2, -2, -381, -4421,
        1, 1, 1, 0, 351, 0,               3, 0, -2, 0, -340, 0,
        4, 0, -3, 0, 330, 0,              2, -1, 2, 0, 327, 0,
        0, 2, 1, 0, -323, 1165,           1, 1, -1, 0, 299, 0,
        2, 0, 3, 0, 294, 0,               2, 0, -1, -2, 0, 8752
    ]

    /// Meeus table 47.B (largest 30 terms): D, M, M', F, Σb (1e-6 °).
    static let moonBTerms: [Double] = [
        0, 0, 0, 1, 5128122,    0, 0, 1, 1, 280602,     0, 0, 1, -1, 277693,
        2, 0, 0, -1, 173237,    2, 0, -1, 1, 55413,     2, 0, -1, -1, 46271,
        2, 0, 0, 1, 32573,      0, 0, 2, 1, 17198,      2, 0, 1, -1, 9266,
        0, 0, 2, -1, 8822,      2, -1, 0, -1, 8216,     2, 0, -2, -1, 4324,
        2, 0, 1, 1, 4200,       2, 1, 0, -1, -3359,     2, -1, -1, 1, 2463,
        2, -1, 0, 1, 2211,      2, -1, -1, -1, 2065,    0, 1, -1, -1, -1870,
        4, 0, -1, -1, 1828,     0, 1, 0, 1, -1794,      0, 0, 0, 3, -1749,
        0, 1, -1, 1, -1565,     1, 0, 0, 1, -1491,      0, 1, 1, 1, -1475,
        0, 1, 1, -1, -1410,     0, 1, 0, -1, -1344,     1, 0, 0, -1, -1335,
        0, 0, 3, 1, 1107,       4, 0, 0, -1, 1021,      4, 0, -1, 1, 833
    ]

    struct MoonEcliptic {
        var lambda: Double      // apparent longitude, radians (equinox of date)
        var beta: Double        // latitude, radians
        var distanceKm: Double
    }

    static func moonEcliptic(t: Double) -> MoonEcliptic {
        let t2 = t * t, t3 = t2 * t, t4 = t3 * t
        let lp = norm360(218.3164477 + 481267.88123421 * t - 0.0015786 * t2 + t3 / 538841 - t4 / 65194000) * deg
        let d = norm360(297.8501921 + 445267.1114034 * t - 0.0018819 * t2 + t3 / 545868 - t4 / 113065000) * deg
        let m = norm360(357.5291092 + 35999.0502909 * t - 0.0001536 * t2 + t3 / 24490000) * deg
        let mp = norm360(134.9633964 + 477198.8675055 * t + 0.0087414 * t2 + t3 / 69699 - t4 / 14712000) * deg
        let f = norm360(93.2720950 + 483202.0175233 * t - 0.0036539 * t2 - t3 / 3526000 + t4 / 863310000) * deg
        let a1 = (119.75 + 131.849 * t) * deg
        let a2 = (53.09 + 479264.290 * t) * deg
        let a3 = (313.45 + 481266.484 * t) * deg
        let e = 1 - 0.002516 * t - 0.0000074 * t2

        var sl = 0.0, sr = 0.0, sb = 0.0
        var i = 0
        while i < moonLRTerms.count {
            let cm = moonLRTerms[i + 1]
            let arg = moonLRTerms[i] * d + cm * m + moonLRTerms[i + 2] * mp + moonLRTerms[i + 3] * f
            let ef = cm == 0 ? 1 : (abs(cm) == 1 ? e : e * e)
            sl += moonLRTerms[i + 4] * ef * sin(arg)
            sr += moonLRTerms[i + 5] * ef * cos(arg)
            i += 6
        }
        i = 0
        while i < moonBTerms.count {
            let cm = moonBTerms[i + 1]
            let arg = moonBTerms[i] * d + cm * m + moonBTerms[i + 2] * mp + moonBTerms[i + 3] * f
            let ef = cm == 0 ? 1 : (abs(cm) == 1 ? e : e * e)
            sb += moonBTerms[i + 4] * ef * sin(arg)
            i += 5
        }
        sl += 3958 * sin(a1) + 1962 * sin(lp - f) + 318 * sin(a2)
        sb += -2235 * sin(lp) + 382 * sin(a3) + 175 * sin(a1 - f) + 175 * sin(a1 + f)
            + 127 * sin(lp - mp) - 115 * sin(lp + mp)

        let omega = (125.04452 - 1934.136261 * t) * deg
        let nutationLon = -0.00478 * sin(omega)   // dominant nutation term, degrees
        return MoonEcliptic(lambda: lp + (sl / 1e6 + nutationLon) * deg,
                            beta: sb / 1e6 * deg,
                            distanceKm: 385000.56 + sr / 1000)
    }

    static func moonInfo(t: Double, frame: LocalFrame, sun: SunEcliptic) -> MoonInfo {
        let mo = moonEcliptic(t: t)
        let cb = cos(mo.beta)
        let ecl = SIMD3(cb * cos(mo.lambda), cb * sin(mo.lambda), sin(mo.beta))
        let earthRadiusKm = 6378.14
        // Geocentric ENU position in Earth radii, minus the observer (spherical Earth) → topocentric.
        let geo = frame.toENU * eclipticToEquatorial(ecl, obliquity: sun.obliquity) * (mo.distanceKm / earthRadiusKm)
        let topo = geo - SIMD3(0, 0, 1)
        let topoKm = simd_length(topo) * earthRadiusKm

        // Phase angle (Meeus 48.2–48.3) and illuminated fraction.
        let sunKm = sun.distanceAU * 149597870.7
        let cosPsi = cb * cos(mo.lambda - sun.lambda)
        let psi = acos(clamp(cosPsi))
        let i = atan2(sunKm * sin(psi), mo.distanceKm - sunKm * cosPsi)
        let illumination = (1 + cos(i)) / 2
        let phase = norm360((mo.lambda - sun.lambda) / deg) / 360

        return MoonInfo(position: horizontal(topo, refract: true), phase: phase, illumination: illumination,
                        angularDiameterDeg: 2 * asin(1737.4 / topoKm) / deg)
    }
}
