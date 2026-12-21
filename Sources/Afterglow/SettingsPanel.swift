import SwiftUI

struct SettingsPanel: View {
    @Bindable var settings: Settings
    let openPrivacy: () -> Void
    let quit: () -> Void

    @State private var opensAtLogin = LoginItem.isOn
    @State private var loginProblem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            header
            if settings.needsPermission {
                Button("Allow Audio Capture…", action: openPrivacy).controlSize(.small)
            }
            Divider()
            swatches
            VStack(spacing: 8) {
                slider("Brightness", $settings.brightness, 0.3...1.8, "\(Int(settings.brightness * 100))%")
                slider("Thickness", $settings.thickness, 0.4...3, "\(Int(settings.thickness * 100))%")
                slider("Movement", $settings.movement, 0...3, "\(Int(settings.movement * 100))%")
                slider("Beat punch", $settings.punch, 0...1.6, "\(Int(settings.punch * 100))%")
                slider("Delay", $settings.delay, 0...0.5, "\(Int((settings.delay * 1000).rounded())) ms")
                    .help("Raise this if the light runs ahead of Bluetooth headphones or speakers.")
            }
            .disabled(!settings.enabled)
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 300)
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Afterglow").font(.headline)
                Text(settings.enabled ? settings.status : "Off")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Toggle("Glow", isOn: $settings.enabled).toggleStyle(.switch).labelsHidden()
        }
    }

    private var swatches: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(settings.palette?.rawValue ?? "Album cover").font(.subheadline)
            HStack(spacing: 0) {
                swatch(nil)
                ForEach(Palette.allCases, id: \.self) { palette in
                    Spacer(minLength: 0)
                    swatch(palette)
                }
            }
        }
        .disabled(!settings.enabled)
        .opacity(settings.enabled ? 1 : 0.5)
    }

    private func swatch(_ palette: Palette?) -> some View {
        let isPicked = settings.palette == palette
        return Button { settings.palette = palette } label: {
            Circle()
                .fill(AngularGradient(colors: colors(palette), center: .center))
                .overlay {
                    if palette == nil {
                        Image(systemName: "music.note").font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white).shadow(color: .black.opacity(0.6), radius: 1.5)
                    }
                }
                .frame(width: 24, height: 24)
                .padding(3)
                .overlay { Circle().strokeBorder(.primary, lineWidth: isPicked ? 2 : 0) }
        }
        .buttonStyle(.plain)
        .help(palette?.rawValue ?? "Album cover")
        .accessibilityLabel(palette?.rawValue ?? "Album cover")
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    private func colors(_ palette: Palette?) -> [Color] {
        let four = (palette ?? .moon).colors
        let light = palette == nil ? settings.albumColors ?? [] : []
        let list = light.isEmpty
            ? [four.0, four.1, four.2, four.3].map { SIMD3($0.x, $0.y, $0.z) } : light
        return (list + list.prefix(1)).map { Color(red: Double($0.x), green: Double($0.y), blue: Double($0.z)) }
    }

    private func slider(
        _ title: String, _ value: Binding<Float>, _ range: ClosedRange<Float>, _ reading: String
    ) -> some View {
        HStack(spacing: 8) {
            Text(title).frame(width: 74, alignment: .leading)
            Slider(value: value, in: range) { Text(title) }.labelsHidden().controlSize(.small)
            Text(reading).monospacedDigit().foregroundStyle(.secondary).frame(width: 46, alignment: .trailing)
        }
        .font(.callout)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Toggle("Open at login", isOn: $opensAtLogin)
                    .toggleStyle(.checkbox)
                    .onChange(of: opensAtLogin) { _, on in
                        guard on != LoginItem.isOn else { return }
                        loginProblem = LoginItem.set(on)
                        opensAtLogin = LoginItem.isOn
                    }
                Spacer()
                Button("Reset", action: settings.resetSliders).disabled(settings.slidersAreDefault)
                Button("Quit", action: quit)
            }
            .controlSize(.small)
            if let loginProblem { Text(loginProblem).font(.caption).foregroundStyle(.red) }
        }
    }
}
