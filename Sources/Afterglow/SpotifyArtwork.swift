import AfterglowCore
import AppKit
import OSLog

/// Watches Spotify's current track and reports the colours of its cover.
@MainActor
final class SpotifyArtwork {
    private let onColors: ([SIMD3<Float>]?) -> Void
    private let log = Logger(subsystem: "wtf.cryo.afterglow", category: "artwork")
    // Asking Spotify can block for a while (macOS shows a permission prompt the first time).
    private let queue = DispatchQueue(label: "afterglow.spotify", qos: .utility)
    private var current: URL?
    private var observer: (any NSObjectProtocol)?

    init(onColors: @escaping ([SIMD3<Float>]?) -> Void) {
        self.onColors = onColors
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        refresh()
    }

    func refresh() {
        // Without this check the script below would launch Spotify.
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.spotify.client").isEmpty else { return }
        Task {
            guard let url = await artworkURL(), url != current else { return }
            do {
                let (data, _) = try await URLSession.shared.data(from: url)
                let colors = Self.pixels(data).flatMap(albumColors)
                current = url
                log.notice("new cover, \(colors == nil ? "no colour in it" : "colours found", privacy: .public)")
                onColors(colors)
            } catch {
                log.error("cover download failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    private func artworkURL() async -> URL? {
        let (address, failure) = await withCheckedContinuation { continuation in
            queue.async {
                var error: NSDictionary?
                let script = NSAppleScript(source: "tell application id \"com.spotify.client\" to artwork url of current track")
                let result = script?.executeAndReturnError(&error).stringValue
                continuation.resume(returning: (result, error?[NSAppleScript.errorMessage] as? String))
            }
        }
        if let failure { log.error("Spotify didn't answer: \(failure, privacy: .public)") }
        return address.flatMap { URL(string: $0) }
    }

    private static func pixels(_ data: Data) -> [UInt8]? {
        let side = 48
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
        guard let base = context.data else { return nil }
        return Array(UnsafeRawBufferPointer(start: base, count: side * side * 4))
    }
}
