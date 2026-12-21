import AfterglowCore
import AppKit
import MetalKit

enum Palette: String, CaseIterable {
    case ember = "Ember", ice = "Ice", neon = "Neon", aurora = "Aurora", rainbow = "Rainbow", moon = "Moonlight"

    var colors: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) {
        func rgb(_ hex: UInt32) -> SIMD4<Float> {
            SIMD4(Float(hex >> 16 & 255), Float(hex >> 8 & 255), Float(hex & 255), 255) / 255
        }
        return switch self {
        case .ember: (rgb(0xFF2410), rgb(0xFF7448), rgb(0xFFEDE4), rgb(0xFF4A2E))
        case .ice: (rgb(0x1E6BFF), rgb(0x4FD8FF), rgb(0xD5F3FF), rgb(0x3C3CFF))
        case .neon: (rgb(0xFF1F9C), rgb(0x8A2BFF), rgb(0x19D3FF), rgb(0xFF5AC8))
        case .aurora: (rgb(0x18E08A), rgb(0x2AC7D9), rgb(0x7A5CFF), rgb(0xA8FF9E))
        case .rainbow: (rgb(0xFF3B30), rgb(0xFFC02E), rgb(0x2BD9A0), rgb(0x5B5BFF))
        case .moon: (rgb(0xFFFFFF), rgb(0xCBD6E8), rgb(0xFFF1E0), rgb(0xA9B8D4))
        }
    }
}

/// Owns the music state every screen draws from.
@MainActor
final class GlowState {
    private let settings: Settings

    init(settings: Settings) { self.settings = settings }

    private(set) var uniforms = GlowUniforms(colors: Palette.ember.colors)

    /// Advances one frame. `levels` is nil when nothing is playing, which fades the glow out.
    func advance(_ levels: Levels?, dt: Float) {
        let level = levels ?? Levels()
        let target: Float = settings.enabled && levels != nil ? 1 : 0
        uniforms.visibility += (target - uniforms.visibility) * min(1, dt / (target > 0 ? 0.35 : 0.9))
        uniforms.hit = level.beat ? settings.punch : uniforms.hit * exp(-dt * 7)
        uniforms.bass = level.bass * settings.punch
        uniforms.high = level.high
        // The arc orbits the screen, stretching with the bass and lunging forward on each beat.
        let length = 0.40 + 0.38 * level.bass + 0.12 * level.mid
        uniforms.length += (length - uniforms.length) * min(1, dt / (length > uniforms.length ? 0.06 : 0.35))
        let speed = 0.05 + 0.14 * level.mid + 0.55 * uniforms.hit
        uniforms.tail = (uniforms.tail + dt * speed * settings.movement).truncatingRemainder(dividingBy: 1)
        uniforms.brightness = settings.brightness
        uniforms.thickness = settings.thickness

        let goal = if let palette = settings.palette {
            palette.colors
        } else if let album = settings.albumColors, album.count == 4 {
            (SIMD4(album[0], 1), SIMD4(album[1], 1), SIMD4(album[2], 1), SIMD4(album[3], 1))
        } else {
            Palette.moon.colors
        }
        let blend = min(1, dt / 0.4)
        uniforms.colors.0 += (goal.0 - uniforms.colors.0) * blend
        uniforms.colors.1 += (goal.1 - uniforms.colors.1) * blend
        uniforms.colors.2 += (goal.2 - uniforms.colors.2) * blend
        uniforms.colors.3 += (goal.3 - uniforms.colors.3) * blend
    }
}

/// A click-through, transparent window covering one whole screen, menu bar and notch included.
@MainActor
final class GlowWindow: NSWindow, MTKViewDelegate {
    private let renderer: GlowRenderer
    private let state: GlowState
    private let notch: SIMD2<Float>
    private let topRadius: Float
    private let metalView: MTKView

    init(screen: NSScreen, renderer: GlowRenderer, state: GlowState) {
        self.renderer = renderer
        self.state = state
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            notch = SIMD2(Float(right.minX - left.maxX), Float(screen.safeAreaInsets.top))
            topRadius = 11
        } else {
            notch = .zero
            topRadius = 0
        }
        metalView = MTKView(frame: CGRect(origin: .zero, size: screen.frame.size), device: renderer.device)
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]

        metalView.colorPixelFormat = .bgra8Unorm
        metalView.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        metalView.layer?.isOpaque = false
        metalView.preferredFramesPerSecond = 60
        metalView.isPaused = true
        metalView.enableSetNeedsDisplay = false
        metalView.delegate = self
        contentView = metalView
        setFrame(screen.frame, display: false)
    }

    // AppKit would otherwise push the window down below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// Hidden windows cost nothing, so only stay on screen while there is light to draw.
    func refreshVisibility() {
        let lit = state.uniforms.visibility > 0.004
        guard lit != isVisible else { return }
        metalView.isPaused = !lit
        if lit { orderFrontRegardless() } else { orderOut(nil) }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable else { return }
        var uniforms = state.uniforms
        uniforms.size = SIMD2(Float(frame.width), Float(frame.height))
        uniforms.notch = notch
        uniforms.topRadius = topRadius
        renderer.draw(uniforms, pass: pass, present: drawable)
    }
}
