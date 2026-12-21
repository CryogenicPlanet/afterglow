import Foundation
import Observation
import ServiceManagement

/// Everything the panel can change. Saved as it changes; pass `store: nil` for a throwaway copy.
@MainActor
@Observable
final class Settings {
    var enabled: Bool { didSet { store?.set(enabled, forKey: "enabled") } }
    /// A fixed palette, or nil to take the colours from the album cover.
    var palette: Palette? { didSet { store?.set(palette?.rawValue, forKey: "palette") } }
    var brightness: Float { didSet { store?.set(brightness, forKey: "brightness") } }
    var thickness: Float { didSet { store?.set(thickness, forKey: "thickness") } }
    var movement: Float { didSet { store?.set(movement, forKey: "movement") } }
    /// How hard the light reacts to beats and bass.
    var punch: Float { didSet { store?.set(punch, forKey: "punch") } }
    /// Seconds to hold the light back. Bluetooth speakers play later than the Mac sends the sound.
    var delay: Float { didSet { store?.set(delay, forKey: "delay") } }

    /// Not settings, but the panel shows them.
    var albumColors: [SIMD3<Float>]?
    var status = "Waiting for Spotify"
    var needsPermission = false

    @ObservationIgnored private let store: UserDefaults?

    init(store: UserDefaults?) {
        self.store = store
        func number(_ key: String, _ fallback: Float) -> Float { store?.object(forKey: key) as? Float ?? fallback }
        enabled = store?.object(forKey: "enabled") as? Bool ?? true
        palette = store?.string(forKey: "palette").flatMap(Palette.init)
        brightness = number("brightness", 1)
        thickness = number("thickness", 1)
        movement = number("movement", 1)
        punch = number("punch", 1)
        delay = number("delay", 0)
    }

    func resetSliders() {
        (brightness, thickness, movement, punch, delay) = (1, 1, 1, 1, 0)
    }

    var slidersAreDefault: Bool {
        brightness == 1 && thickness == 1 && movement == 1 && punch == 1 && delay == 0
    }
}

enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    /// Returns a message if macOS refused.
    static func set(_ on: Bool) -> String? {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
