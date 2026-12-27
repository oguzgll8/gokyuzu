// Gökyüzü — shared Metal pipeline used by both the live view and the offscreen image renderer.

import Foundation
import Metal
import CoreGraphics
import simd

/// Device, queue and compiled pipelines. Created once, shared by all views.
final class SkyRendererCore {
    static let shared: SkyRendererCore? = SkyRendererCore()

    static let lutWidth = 192
    static let lutHeight = 128
    static let colorFormat: MTLPixelFormat = .bgra8Unorm

    let device: MTLDevice
    let queue: MTLCommandQueue
    let lutPipeline: MTLRenderPipelineState
    let bgPipeline: MTLRenderPipelineState
    let compositePipeline: MTLRenderPipelineState
    let starPipeline: MTLRenderPipelineState
    let planetPipeline: MTLRenderPipelineState
    let linePipeline: MTLRenderPipelineState
    let meteorPipeline: MTLRenderPipelineState
    let precipPipeline: MTLRenderPipelineState

    private init?() {
        guard let dev = MTLCreateSystemDefaultDevice(), let q = dev.makeCommandQueue() else {
            NSLog("Gökyüzü: Metal is unavailable")
            return nil
        }
        device = dev
        queue = q
        q.label = "Gokyuzu.sky"
        let lib: MTLLibrary
        do {
            let opts = MTLCompileOptions()
            lib = try dev.makeLibrary(source: SkyShaderSource.code, options: opts)
        } catch {
            NSLog("Gökyüzü: shader compile failed: \(error)")
            return nil
        }
        func make(_ v: String, _ f: String, _ format: MTLPixelFormat, additive: Bool) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = lib.makeFunction(name: v)
            d.fragmentFunction = lib.makeFunction(name: f)
            d.colorAttachments[0].pixelFormat = format
            if additive {
                let a = d.colorAttachments[0]!
                a.isBlendingEnabled = true
                a.rgbBlendOperation = .add
                a.alphaBlendOperation = .add
                a.sourceRGBBlendFactor = .one
                a.destinationRGBBlendFactor = .one
                a.sourceAlphaBlendFactor = .zero
                a.destinationAlphaBlendFactor = .one
            }
            do { return try dev.makeRenderPipelineState(descriptor: d) } catch {
                NSLog("Gökyüzü: pipeline \(v)/\(f) failed: \(error)")
                return nil
            }
        }
        let cf = SkyRendererCore.colorFormat
        guard let lut = make("fs_vert", "lut_frag", .rgba16Float, additive: false),
              let bg = make("fs_vert", "bg_frag", cf, additive: false),
              let comp = make("fs_vert", "comp_frag", cf, additive: false),
              let star = make("star_vert", "star_frag", cf, additive: true),
              let planet = make("planet_vert", "star_frag", cf, additive: true),
              let line = make("line_vert", "line_frag", cf, additive: true),
              let meteor = make("meteor_vert", "meteor_frag", cf, additive: true),
              let precip = make("precip_vert", "precip_frag", cf, additive: true)
        else { return nil }
        lutPipeline = lut; bgPipeline = bg; compositePipeline = comp
        starPipeline = star; planetPipeline = planet; linePipeline = line; meteorPipeline = meteor
        precipPipeline = precip
    }
}

/// A shooting star in view pixel coordinates (origin bottom-left).
struct SkyMeteorDraw {
    var head: SIMD2<Float>
    var tail: SIMD2<Float>
    var alpha: Float
    var widthPx: Float
}

/// Everything needed to encode one frame.
struct SkyFrameInputs {
    var state: SkyVisualState
    var geometry: SkyViewGeometry
    var time: Double
    var starInterp: Double
    var planets: [SIMD4<Float>]     // pairs: (alt, az, mag, 0), (r, g, b, 0)
    var meteor: SkyMeteorDraw?
}

/// Per-target GPU resources (one per view, or one per offscreen render).
final class SkyTargetResources {
    let core: SkyRendererCore
    let sunLUT: MTLTexture
    let moonLUT: MTLTexture
    private(set) var cache: MTLTexture?
    private var lutSunAlt = Double.nan
    private var lutMoonAlt = Double.nan
    private var lastBG: BGUniforms?

    private(set) var starsCur: MTLBuffer?
    private(set) var starsPrev: MTLBuffer?
    private(set) var starCount = 0
    private(set) var lines: MTLBuffer?
    private(set) var lineCount = 0

    init?(core: SkyRendererCore) {
        self.core = core
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: SkyRendererCore.lutWidth,
                                                         height: SkyRendererCore.lutHeight, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        guard let a = core.device.makeTexture(descriptor: d), let b = core.device.makeTexture(descriptor: d) else { return nil }
        sunLUT = a; moonLUT = b
    }

    func invalidateBackground() { lastBG = nil }

    /// True when the cached sky already shows this state (nothing to redraw except the overlay).
    func showsBackground(_ s: SkyVisualState, _ g: SkyViewGeometry) -> Bool {
        let bg = SkyUniformBuilder.background(s, g)
        guard let last = lastBG, !needsLUT(s.sunAlt, lutSunAlt, key: bg.expo.x),
              !needsLUT(s.moonAlt, lutMoonAlt, key: bg.expo.y) else { return false }
        return SkyTargetResources.nearlyEqual(last, bg)
    }

    /// Tiny sky motions (≈0.25°/min, about half a pixel here) are invisible: only refresh LUTs / the cached
    /// sky past a tolerance. A light that adds nothing (key 0: sun at night, moon by day) needs no refresh.
    private func needsLUT(_ alt: Double, _ rendered: Double, key: Float) -> Bool {
        rendered.isNaN || (key > 0 && abs(alt - rendered) >= 4e-4)
    }

    /// Background uniforms are "the same picture" when only sky positions moved by less than ~0.04°.
    static func nearlyEqual(_ a: BGUniforms, _ b: BGUniforms) -> Bool {
        func close(_ x: SIMD4<Float>, _ y: SIMD4<Float>, _ tol: Float) -> Bool {
            let d = abs(x - y)
            return max(max(d.x, d.y), max(d.z, d.w)) <= tol
        }
        let angTol: Float = 7e-4
        return a.view == b.view && a.px == b.px && a.facing == b.facing
            && close(a.sun, b.sun, angTol) && close(a.moon, b.moon, angTol)
            && close(a.moonLight, b.moonLight, 2e-3) && close(a.gc, b.gc, angTol) && close(a.gnp, b.gnp, angTol)
            && close(a.sunColor, b.sunColor, 2e-3) && close(a.moonColor, b.moonColor, 2e-3)
            && close(a.night, b.night, 2e-3)   // expo is derived from the (already compared) sun/moon state
            && a.grade0 == b.grade0 && a.grade1 == b.grade1 && close(a.grade2, b.grade2, 1e-3) && a.horizon == b.horizon
            && close(a.weather0, b.weather0, 2e-3)
            && abs(a.weather1.x - b.weather1.x) <= 2e-3 && abs(a.weather1.y - b.weather1.y) <= 2e-3
            && abs(a.weather1.z - b.weather1.z) <= 2e-3
            // clouds drift very slowly: refresh the cached sky every ~8 s of drift while clouds are visible
            && (a.weather0.w < 0.01 || abs(a.weather1.w - b.weather1.w) <= 8)
    }

    func setStars(current: [SIMD4<Float>], previous: [SIMD4<Float>]?) {
        starCount = current.count
        guard !current.isEmpty else { starsCur = nil; starsPrev = nil; return }
        let len = current.count * MemoryLayout<SIMD4<Float>>.stride
        starsCur = core.device.makeBuffer(bytes: current, length: len, options: .storageModeShared)
        if let p = previous, p.count == current.count {
            starsPrev = core.device.makeBuffer(bytes: p, length: len, options: .storageModeShared)
        } else {
            starsPrev = starsCur
        }
    }

    func setLines(_ segs: [SIMD2<Int32>]) {
        lineCount = segs.count
        guard !segs.isEmpty else { lines = nil; return }
        lines = core.device.makeBuffer(bytes: segs, length: segs.count * MemoryLayout<SIMD2<Int32>>.stride,
                                       options: .storageModeShared)
    }

    private func ensureCache(width: Int, height: Int) -> MTLTexture? {
        if let c = cache, c.width == width, c.height == height { return c }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: SkyRendererCore.colorFormat, width: width,
                                                         height: height, mipmapped: false)
        d.usage = [.renderTarget, .shaderRead]
        d.storageMode = .private
        cache = core.device.makeTexture(descriptor: d)
        lastBG = nil
        return cache
    }

    private func encodeLUT(_ cb: MTLCommandBuffer, texture: MTLTexture, altitude: Double) {
        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = texture
        rp.colorAttachments[0].loadAction = .dontCare
        rp.colorAttachments[0].storeAction = .store
        guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
        var u = LUTUniforms()
        u.p = SIMD4(Float(altitude), Float(SkyAtmosphere.lutScale(altDeg: altitude / skyDeg)),
                    Float(SkyRendererCore.lutWidth), Float(SkyRendererCore.lutHeight))
        enc.setRenderPipelineState(core.lutPipeline)
        enc.setFragmentBytes(&u, length: MemoryLayout<LUTUniforms>.stride, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
    }

    /// Encodes LUT/background updates (only when needed) and the final composite into `target`.
    func encode(_ cb: MTLCommandBuffer, target: MTLTexture, inputs fi: SkyFrameInputs) {
        let s = fi.state
        guard let cache = ensureCache(width: target.width, height: target.height) else { return }
        let bg = SkyUniformBuilder.background(s, fi.geometry)
        var lutChanged = false
        if needsLUT(s.sunAlt, lutSunAlt, key: bg.expo.x) {
            encodeLUT(cb, texture: sunLUT, altitude: s.sunAlt); lutSunAlt = s.sunAlt; lutChanged = true
        }
        if needsLUT(s.moonAlt, lutMoonAlt, key: bg.expo.y) {
            encodeLUT(cb, texture: moonLUT, altitude: s.moonAlt); lutMoonAlt = s.moonAlt; lutChanged = true
        }
        if lutChanged || !(lastBG.map { SkyTargetResources.nearlyEqual($0, bg) } ?? false) {
            let rp = MTLRenderPassDescriptor()
            rp.colorAttachments[0].texture = cache
            rp.colorAttachments[0].loadAction = .dontCare
            rp.colorAttachments[0].storeAction = .store
            if let enc = cb.makeRenderCommandEncoder(descriptor: rp) {
                var u = bg
                enc.setRenderPipelineState(core.bgPipeline)
                enc.setFragmentBytes(&u, length: MemoryLayout<BGUniforms>.stride, index: 0)
                enc.setFragmentTexture(sunLUT, index: 0)
                enc.setFragmentTexture(moonLUT, index: 1)
                enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
                enc.endEncoding()
            }
            lastBG = bg
        }

        let rp = MTLRenderPassDescriptor()
        rp.colorAttachments[0].texture = target
        rp.colorAttachments[0].loadAction = .dontCare
        rp.colorAttachments[0].storeAction = .store
        guard let enc = cb.makeRenderCommandEncoder(descriptor: rp) else { return }
        enc.setRenderPipelineState(core.compositePipeline)
        enc.setFragmentTexture(cache, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)

        var ov = SkyUniformBuilder.overlay(s, fi.geometry, time: fi.time, starInterp: fi.starInterp)
        if let m = fi.meteor {
            ov.metA = SIMD4(m.head.x, m.head.y, m.tail.x, m.tail.y)
            ov.metP = SIMD4(m.alpha, 0, m.widthPx, 0)
        }
        let ovLen = MemoryLayout<OVUniforms>.stride
        let starsVisible = ov.stars.y > 0.001

        if starsVisible, ov.horizon.w > 0.002, let lb = lines, let sc = starsCur, lineCount > 0 {
            var count = UInt32(starCount)
            enc.setRenderPipelineState(core.linePipeline)
            enc.setVertexBuffer(lb, offset: 0, index: 0)
            enc.setVertexBuffer(sc, offset: 0, index: 1)
            enc.setVertexBytes(&ov, length: ovLen, index: 2)
            enc.setVertexBuffer(starsPrev ?? sc, offset: 0, index: 3)
            enc.setVertexBytes(&count, length: 4, index: 4)
            enc.setFragmentBytes(&ov, length: ovLen, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: lineCount)
        }
        if starsVisible, let sc = starsCur, starCount > 0 {
            enc.setRenderPipelineState(core.starPipeline)
            enc.setVertexBuffer(sc, offset: 0, index: 0)
            enc.setVertexBuffer(starsPrev ?? sc, offset: 0, index: 1)
            enc.setVertexBytes(&ov, length: ovLen, index: 2)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: starCount)
        }
        if ov.moon.w > 0.001, ov.grade.z > 0.001, !fi.planets.isEmpty, fi.planets.count <= 256 {
            var pl = fi.planets
            enc.setRenderPipelineState(core.planetPipeline)
            enc.setVertexBytes(&pl, length: pl.count * MemoryLayout<SIMD4<Float>>.stride, index: 0)
            enc.setVertexBytes(&ov, length: ovLen, index: 2)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: pl.count / 2)
        }
        if ov.weather1.x > 0.02, ov.sunInfo.z > 0.001 {
            let count = Int((ov.weather1.y > 0.5 ? 320 : 420) * min(ov.weather1.x, 1)) + 20
            enc.setRenderPipelineState(core.precipPipeline)
            enc.setVertexBytes(&ov, length: ovLen, index: 2)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: count)
        }
        if fi.meteor != nil {
            enc.setRenderPipelineState(core.meteorPipeline)
            enc.setVertexBytes(&ov, length: ovLen, index: 2)
            enc.setFragmentBytes(&ov, length: ovLen, index: 0)
            enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        enc.endEncoding()
    }
}

// MARK: - Snapshot → GPU arrays

enum SkyGPUData {
    static func stars(_ s: SkySnapshot) -> [SIMD4<Float>] {
        s.stars.map { SIMD4(Float($0.position.altitude), Float($0.position.azimuth), $0.magnitude, $0.bv) }
    }
    static func lines(_ s: SkySnapshot) -> [SIMD2<Int32>] {
        s.constellationLines.map { SIMD2($0.a, $0.b) }
    }
    static func planets(_ list: [PlanetInfo]) -> [(SIMD4<Float>, SIMD4<Float>)] {
        list.map {
            (SIMD4(Float($0.position.altitude), Float($0.position.azimuth), Float($0.magnitude), 0),
             SIMD4($0.color.x, $0.color.y, $0.color.z, 0))
        }
    }
    static func flatten(_ p: [(SIMD4<Float>, SIMD4<Float>)]) -> [SIMD4<Float>] {
        var out: [SIMD4<Float>] = []
        out.reserveCapacity(p.count * 2)
        for (a, b) in p { out.append(a); out.append(b) }
        return out
    }
}
