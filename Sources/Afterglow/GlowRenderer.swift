import Metal
import simd

/// Must match `Uniforms` in the shader below.
struct GlowUniforms {
    var colors: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>)
    var size = SIMD2<Float>(1, 1)
    /// Notch width and height in points; zero when the screen has none.
    var notch = SIMD2<Float>(0, 0)
    /// Where the arc of light starts and how much of the border it covers, in turns (0...1).
    var tail: Float = 0
    var length: Float = 0.4
    var bass: Float = 0
    var high: Float = 0
    /// 1 at the moment of a beat, then quickly back to 0.
    var hit: Float = 0
    var visibility: Float = 0
    var topRadius: Float = 0
    var brightness: Float = 1
    var thickness: Float = 1
}

@MainActor
final class GlowRenderer {
    let device: any MTLDevice
    private let queue: any MTLCommandQueue
    private let pipeline: any MTLRenderPipelineState

    init?() {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { return nil }
        do {
            let library = try device.makeLibrary(source: Self.shader, options: nil)
            let descriptor = MTLRenderPipelineDescriptor()
            descriptor.vertexFunction = library.makeFunction(name: "fullscreen")
            descriptor.fragmentFunction = library.makeFunction(name: "glow")
            descriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
            pipeline = try device.makeRenderPipelineState(descriptor: descriptor)
        } catch {
            NSLog("Afterglow: shader failed to build: \(error)")
            return nil
        }
        self.device = device
        self.queue = queue
    }

    @discardableResult
    func draw(_ uniforms: GlowUniforms, pass: MTLRenderPassDescriptor, present: (any MTLDrawable)?) -> (any MTLCommandBuffer)? {
        var uniforms = uniforms
        guard let buffer = queue.makeCommandBuffer(),
              let encoder = buffer.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&uniforms, length: MemoryLayout<GlowUniforms>.stride, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        if let present { buffer.present(present) }
        buffer.commit()
        return buffer
    }

    // Compiled at launch, so building the app doesn't need Xcode's separate Metal toolchain.
    private static let shader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Uniforms {
        float4 colors[4];
        float2 size;
        float2 notch;
        float tail, length, bass, high;
        float hit, visibility, topRadius, brightness;
        float thickness;
    };

    struct Vertex { float4 position [[position]]; float2 uv; };

    vertex Vertex fullscreen(uint id [[vertex_id]]) {
        float2 uv = float2((id << 1) & 2, id & 2);
        return { float4(uv.x * 2 - 1, 1 - uv.y * 2, 0, 1), uv };
    }

    static float roundedBox(float2 p, float2 halfSize, float radius) {
        float2 q = abs(p) - halfSize + radius;
        return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
    }

    // How far along the border the nearest edge point is, clockwise from the top left.
    static float along(float2 p, float2 s) {
        float top = p.y, right = s.x - p.x, bottom = s.y - p.y, left = p.x;
        float m = min(min(top, bottom), min(left, right));
        if (m == top) return p.x;
        if (m == right) return s.x + p.y;
        if (m == bottom) return s.x + s.y + (s.x - p.x);
        return 2 * s.x + s.y + (s.y - p.y);
    }

    fragment float4 glow(Vertex in [[stage_in]], constant Uniforms& u [[buffer(0)]]) {
        float2 p = in.uv * u.size;
        float2 centre = u.size * 0.5;

        // d: distance inwards from the visible edge, going around the notch.
        float radius = p.y < centre.y ? u.topRadius : 0.0;
        float d = -roundedBox(p - centre, centre, radius);
        if (u.notch.x > 0) {
            float2 np = float2(p.x - centre.x, p.y);
            d = min(d, roundedBox(np, u.notch * float2(0.5, 1.0), 9.0));
        }
        // Keep the band the same apparent size on a big external display.
        float scale = max(1.0, u.size.y / 1117.0);
        float width = (5.0 + 7.0 * u.bass + 5.0 * u.hit) * scale * u.thickness;
        if (d < -1.0 || d > width * 14 || u.visibility < 0.002) return float4(0);
        d = max(d, 0.0);

        // x runs 0...1 from the tail of the arc to its head; past 1 the border is dark.
        float perimeter = 2 * (u.size.x + u.size.y);
        float turn = along(p, u.size) / perimeter;
        float x = fract(turn - u.tail) / u.length;
        float arc = smoothstep(0.0, 0.30, x) * (1 - smoothstep(0.86, 1.0, x));
        arc *= 1 + 0.35 * u.high * sin(turn * 170 + u.tail * 60);

        // Deep colour in the tail, through the mid tone to a pale hot spot, then colour again.
        float3 color = mix(u.colors[0].rgb, u.colors[1].rgb, smoothstep(0.05, 0.45, x));
        color = mix(color, u.colors[2].rgb, smoothstep(0.35, 0.72, x));
        color = mix(color, u.colors[3].rgb, smoothstep(0.78, 0.98, x));

        float band = 1 - smoothstep(width * 0.35, width, d);
        float halo = 0.42 * exp(-d / (width * 1.1)) + 0.13 * exp(-d / (width * 3.2));
        halo *= 1 - smoothstep(width * 9, width * 14, d);
        float light = arc * (0.62 + 0.30 * u.bass + 0.35 * u.hit);
        float alpha = saturate((band * 0.85 + halo) * light * u.brightness) * u.visibility;
        // A little noise hides banding in the long dark falloff.
        float noise = fract(sin(dot(in.position.xy, float2(12.9898, 78.233))) * 43758.5453) - 0.5;
        alpha = saturate(alpha + noise / 255.0 * step(0.004, alpha));
        return float4(color * alpha, alpha);
    }
    """
}
