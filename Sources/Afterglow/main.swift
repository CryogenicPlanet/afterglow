import AfterglowCore
import AppKit

let arguments = CommandLine.arguments
if let index = arguments.firstIndex(of: "--render"), index + 1 < arguments.count {
    do {
        try Preview.render(into: URL(fileURLWithPath: arguments[index + 1]))
        exit(0)
    } catch {
        print("Afterglow: \(error)")
        exit(1)
    }
}

let app = NSApplication.shared
let source = arguments.firstIndex(of: "--app").flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
let delegate = AppDelegate(demo: arguments.contains("--demo"), bundleID: source ?? "com.spotify.client",
                           showSettings: arguments.contains("--settings"))
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
