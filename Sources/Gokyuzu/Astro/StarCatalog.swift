// Gökyüzü — lazily parsed star catalog (data in StarCatalogData.swift, from d3-celestial, BSD-3).

import Foundation
import simd

extension Astronomy {

    struct Catalog {
        var vectors: [SIMD3<Double>]   // J2000 equatorial unit vectors
        var mags: [Float]
        var bvs: [Float]
        var lines: [LineSegment]       // indices into the arrays above (catalog order)
    }

    /// Parsed once on first use (Swift static lets are lazy and thread-safe).
    static let catalog: Catalog = {
        var vectors = [SIMD3<Double>](), mags = [Float](), bvs = [Float]()
        vectors.reserveCapacity(5100); mags.reserveCapacity(5100); bvs.reserveCapacity(5100)
        for line in StarCatalogData.starsCSV.split(separator: "\n") {
            let f = line.split(separator: ",")
            guard f.count == 4, let ra = Double(f[0]), let dec = Double(f[1]),
                  let mag = Float(f[2]), let bv = Float(f[3]) else { continue }
            vectors.append(unitVector(raDeg: ra, decDeg: dec))
            mags.append(mag)
            bvs.append(bv)
        }
        var lines = [LineSegment]()
        for line in StarCatalogData.constellationPairs.split(separator: "\n") {
            let f = line.split(separator: ",")
            guard f.count == 2, let a = Int32(f[0]), let b = Int32(f[1]),
                  a >= 0, b >= 0, Int(a) < vectors.count, Int(b) < vectors.count else { continue }
            lines.append(LineSegment(a: a, b: b))
        }
        return Catalog(vectors: vectors, mags: mags, bvs: bvs, lines: lines)
    }()
}
