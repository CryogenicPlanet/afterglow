import AfterglowCore
import CoreGraphics
import Foundation
import ImageIO
import Metal
import UniformTypeIdentifiers

/// A made-up 120 BPM track, for looking at the glow without playing any audio.
@MainActor
enum Preview {
    static func levels(at time: Float, dt: Float) -> Levels {
        let phase = time.truncatingRemainder(dividingBy: 0.5)
        var levels = Levels()
        levels.bass = exp(-phase * 5)
        levels.mid = 0.45 + 0.3 * sin(time * 1.1)
        levels.high = 0.3 + 0.3 * sin(time * 3.7)
        levels.beat = phase < dt
        return levels
    }

    /// Writes one still per palette, and a short animation as numbered frames in `frames/`.
    /// Everything is drawn by the real shader on a MacBook-shaped screen with a plain backdrop,
    /// so screenshots never show anyone's desktop.
    static func render(into folder: URL) throws {
        let frames = folder.appending(path: "frames")
        try FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
        let screen = try Screen()
        for palette in Palette.allCases {
            try run(palette, on: screen, ticks: 212...212) { _ in
                folder.appending(path: "\(palette.rawValue.lowercased()).png")
            }
        }
        // 20 frames a second for 6 seconds, after the glow has faded in.
        try run(.ember, on: screen, ticks: 120...479) { tick in
            tick % 3 == 0 ? frames.appending(path: String(format: "%03d.png", (tick - 120) / 3)) : nil
        }
    }

    private static func run(
        _ palette: Palette, on screen: Screen, ticks: ClosedRange<Int>, file: (Int) -> URL?
    ) throws {
        let settings = Settings(store: nil)
        settings.palette = palette
        let state = GlowState(settings: settings)
        let dt: Float = 1 / 60
        for tick in 0...ticks.upperBound {
            state.advance(levels(at: Float(tick) * dt, dt: dt), dt: dt)
            if ticks.contains(tick), let url = file(tick) { try screen.save(state.uniforms, to: url) }
        }
    }

    struct Failure: Error { let reason: String }

    /// An offscreen 16-inch MacBook Pro display.
    @MainActor
    private final class Screen {
        private let width = 1728, height = 1117
        private let notch = CGSize(width: 185, height: 32)
        private let renderer: GlowRenderer
        private let texture: any MTLTexture

        init() throws {
            guard let renderer = GlowRenderer() else { throw Failure(reason: "no Metal device") }
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false)
            descriptor.usage = [.renderTarget]
            descriptor.storageMode = .shared
            guard let texture = renderer.device.makeTexture(descriptor: descriptor) else {
                throw Failure(reason: "no texture")
            }
            self.renderer = renderer
            self.texture = texture
        }

        func save(_ state: GlowUniforms, to url: URL) throws {
            var uniforms = state
            uniforms.size = SIMD2(Float(width), Float(height))
            uniforms.notch = SIMD2(Float(notch.width), Float(notch.height))
            uniforms.topRadius = 11
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = texture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            pass.colorAttachments[0].storeAction = .store
            renderer.draw(uniforms, pass: pass, present: nil)?.waitUntilCompleted()

            guard let light = context(), let canvas = context(), let pixels = light.data else {
                throw Failure(reason: "no bitmap")
            }
            texture.getBytes(pixels, bytesPerRow: width * 4,
                             from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
            drawBackdrop(canvas)
            if let glow = light.makeImage() { canvas.draw(glow, in: bounds) }
            guard let image = canvas.makeImage(),
                  let output = CGImageDestinationCreateWithURL(
                    url as CFURL, UTType.png.identifier as CFString, 1, nil)
            else { throw Failure(reason: "no image") }
            CGImageDestinationAddImage(output, image, nil)
            guard CGImageDestinationFinalize(output) else { throw Failure(reason: "couldn't write \(url.path)") }
        }

        private var bounds: CGRect { CGRect(x: 0, y: 0, width: width, height: height) }

        private func context() -> CGContext? {
            CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: CGColorSpaceCreateDeviceRGB(),
                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        }

        private func drawBackdrop(_ canvas: CGContext) {
            let colors = [CGColor(red: 0.10, green: 0.10, blue: 0.16, alpha: 1), CGColor(red: 0.02, green: 0.02, blue: 0.04, alpha: 1)]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1]) {
                canvas.drawLinearGradient(gradient, start: CGPoint(x: 0, y: height), end: .zero, options: [])
            }
            canvas.setFillColor(CGColor(gray: 0, alpha: 1))
            let cutout = CGRect(x: (CGFloat(width) - notch.width) / 2, y: CGFloat(height) - notch.height,
                                width: notch.width, height: notch.height + 20)
            canvas.addPath(CGPath(roundedRect: cutout, cornerWidth: 9, cornerHeight: 9, transform: nil))
            canvas.fillPath()
        }
    }
}
