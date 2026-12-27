// Gökyüzü — offscreen still rendering through the same Metal pipeline as the live view.

import Foundation
import Metal
import CoreGraphics
import simd

public enum SkyImageRenderer {
    /// Offscreen still image (wallpaper / lock screen sync and screenshots).
    /// Safe to call from any thread; it waits for the GPU, so call it off the main thread.
    /// `canvasRect` selects one display's slice of a multi-display panorama (default: the whole canvas).
    public static func render(size: CGSize, snapshot: SkySnapshot, settings: RenderSettings,
                              canvasRect: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)) -> CGImage? {
        guard let core = SkyRendererCore.shared else { return nil }
        let w = Int(size.width.rounded()), h = Int(size.height.rounded())
        guard w > 0, h > 0, w <= 16384, h <= 16384 else { return nil }
        guard let res = SkyTargetResources(core: core) else { return nil }

        let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: SkyRendererCore.colorFormat, width: w, height: h,
                                                          mipmapped: false)
        td.usage = [.renderTarget, .shaderRead]
        td.storageMode = .private
        let rowBytes = w * 4
        guard let target = core.device.makeTexture(descriptor: td),
              let readback = core.device.makeBuffer(length: rowBytes * h, options: .storageModeShared),
              let cb = core.queue.makeCommandBuffer() else { return nil }

        let state = SkyVisualState(snapshot: snapshot, settings: settings)
        res.setStars(current: SkyGPUData.stars(snapshot), previous: nil)
        res.setLines(SkyGPUData.lines(snapshot))
        // Still images are typically shown at Retina scale on large displays.
        let pxScale: Double = h > 1300 ? 2 : 1
        let geo = SkyViewGeometry(canvasRect: canvasRect, pixelWidth: Double(w), pixelHeight: Double(h), pxScale: pxScale)
        let time = snapshot.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000)
        let planets = SkyGPUData.flatten(SkyGPUData.planets(snapshot.planets))
        let inputs = SkyFrameInputs(state: state, geometry: geo, time: time, starInterp: 1,
                                    planets: planets, meteor: nil)
        res.encode(cb, target: target, inputs: inputs)
        if let blit = cb.makeBlitCommandEncoder() {
            blit.copy(from: target, sourceSlice: 0, sourceLevel: 0, sourceOrigin: MTLOrigin(x: 0, y: 0, z: 0),
                      sourceSize: MTLSize(width: w, height: h, depth: 1), to: readback, destinationOffset: 0,
                      destinationBytesPerRow: rowBytes, destinationBytesPerImage: rowBytes * h)
            blit.endEncoding()
        }
        cb.commit()
        cb.waitUntilCompleted()
        guard cb.status == .completed else { return nil }

        let data = Data(bytes: readback.contents(), count: rowBytes * h)
        guard let provider = CGDataProvider(data: data as CFData),
              let cs = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let info = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue)
        return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: rowBytes, space: cs,
                       bitmapInfo: info, provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }
}
