// Draws the app icon: a dark screen with a notch and the ember arc running around its edge.
// Usage: swift scripts/icon.swift <output.iconset folder>
import AppKit
import SwiftUI

struct Screen: Shape {
    func path(in r: CGRect) -> Path {
        let corner = r.width * 0.2, notch = CGSize(width: r.width * 0.34, height: r.width * 0.085)
        let small = r.width * 0.032
        let left = r.midX - notch.width / 2, right = r.midX + notch.width / 2, bottom = r.minY + notch.height
        var p = Path()
        p.move(to: CGPoint(x: r.minX + corner, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: left, y: r.minY), tangent2End: CGPoint(x: left, y: bottom), radius: small)
        p.addArc(tangent1End: CGPoint(x: left, y: bottom), tangent2End: CGPoint(x: right, y: bottom), radius: small)
        p.addArc(tangent1End: CGPoint(x: right, y: bottom), tangent2End: CGPoint(x: right, y: r.minY), radius: small)
        p.addArc(tangent1End: CGPoint(x: right, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: small)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.maxY), radius: corner)
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY), radius: corner)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.minY), radius: corner)
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY), radius: corner)
        p.closeSubpath()
        return p
    }
}

struct Icon: View {
    private func hex(_ v: UInt32, _ a: Double = 1) -> Color {
        Color(.sRGB, red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255, opacity: a)
    }
    private var light: AngularGradient {
        // Clockwise from the lower left: a red tail, peach, a pale hot spot, then red again.
        AngularGradient(stops: [
            .init(color: hex(0x3A0E0C), location: 0), .init(color: hex(0xFF2410), location: 0.16),
            .init(color: hex(0xFF7448), location: 0.38), .init(color: hex(0xFFF3EC), location: 0.60),
            .init(color: hex(0xFFD9C6), location: 0.70), .init(color: hex(0xFF4A2E), location: 0.86),
            .init(color: hex(0x3A0E0C), location: 1),
        ], center: .center, startAngle: .degrees(130), endAngle: .degrees(490))
    }
    var body: some View {
        let tile = RoundedRectangle(cornerRadius: 185, style: .continuous)
        ZStack {
            tile.fill(LinearGradient(colors: [hex(0x2A2433), hex(0x0B0A10)], startPoint: .top, endPoint: .bottom))
            ZStack {
                Screen().fill(hex(0x050409))
                Screen().stroke(light, lineWidth: 120).blur(radius: 70).opacity(0.75)
                Screen().stroke(light, lineWidth: 58).blur(radius: 20)
            }
            .clipShape(Screen())
            .frame(width: 610, height: 610)
            Screen().stroke(light, lineWidth: 36).frame(width: 610, height: 610)
            tile.strokeBorder(.white.opacity(0.10), lineWidth: 3)
        }
        .frame(width: 824, height: 824)
        .clipShape(tile)
        .shadow(color: .black.opacity(0.35), radius: 14, y: 10)
        .frame(width: 1024, height: 1024)
    }
}

@MainActor func write() throws {
    let folder = URL(fileURLWithPath: CommandLine.arguments[1])
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for (points, scale) in [16, 32, 128, 256, 512].flatMap({ [($0, 1), ($0, 2)] }) {
        let renderer = ImageRenderer(content: Icon())
        renderer.scale = CGFloat(points * scale) / 1024
        guard let image = renderer.cgImage,
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { fatalError("couldn't draw the icon") }
        try png.write(to: folder.appending(path: "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
    }
}
try MainActor.assumeIsolated { try write() }
