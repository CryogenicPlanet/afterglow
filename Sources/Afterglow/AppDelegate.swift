import AfterglowCore
import AppKit
import OSLog
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let demo: Bool
    private let showSettings: Bool
    private let settings = Settings(store: .standard)
    private let state: GlowState
    private let audio: AppAudio
    private let log = Logger(subsystem: "wtf.cryo.afterglow", category: "beat")
    private let popover = NSPopover()
    /// Stands in for the popover when the menu bar icon is hidden and there's nothing to point at.
    private let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .closable, .utilityWindow],
                                backing: .buffered, defer: true)
    private var analyzer = BeatAnalyzer()
    private var renderer: GlowRenderer?
    private var window: GlowWindow?
    private var artwork: SpotifyArtwork?
    private var item: NSStatusItem?
    private var frameTimer: Timer?
    private var lastTick = CACurrentMediaTime()
    private var sinceRefresh: TimeInterval = 1
    private var previewTime: Float = 0

    init(demo: Bool, bundleID: String, showSettings: Bool) {
        self.demo = demo
        self.showSettings = showSettings
        state = GlowState(settings: settings)
        audio = AppAudio(bundleID: bundleID)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let renderer = GlowRenderer() else {
            NSLog("Afterglow: no Metal device")
            NSApp.terminate(nil)
            return
        }
        self.renderer = renderer

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = Self.menuBarImage()
        item.button?.setAccessibilityLabel("Afterglow")
        item.button?.target = self
        item.button?.action = #selector(toggleSettings)
        self.item = item

        popover.behavior = .transient
        popover.contentViewController = settingsView()
        panel.title = "Afterglow"
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.contentViewController = settingsView()

        rebuildWindow()
        artwork = SpotifyArtwork { [settings] in settings.albumColors = $0 }
        NotificationCenter.default.addObserver(
            self, selector: #selector(rebuildWindow),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.002
        RunLoop.main.add(timer, forMode: .common)
        frameTimer = timer

        if showSettings { DispatchQueue.main.async { self.toggleSettings() } }
    }

    /// Opening the app again (from Finder or Spotlight) shows the settings, in case the icon is hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !settingsAreOpen { toggleSettings() }
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { audio.stop() }

    private var settingsAreOpen: Bool { popover.isShown || panel.isVisible }

    private func settingsView() -> NSViewController {
        NSHostingController(rootView: SettingsPanel(
            settings: settings, openPrivacy: Self.openPrivacy, quit: { NSApp.terminate(nil) }))
    }

    @objc private func toggleSettings() {
        if settingsAreOpen {
            popover.performClose(nil)
            panel.close()
            return
        }
        NSApp.activate()
        // Menu bar managers hide an icon by moving it off every screen.
        if let button = item?.button, let place = button.window?.frame,
           NSScreen.screens.contains(where: { $0.frame.contains(NSPoint(x: place.midX, y: place.midY)) }) {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        } else if let area = NSScreen.screens.first?.visibleFrame {
            panel.layoutIfNeeded()
            panel.setFrameTopLeftPoint(NSPoint(x: area.maxX - panel.frame.width - 24, y: area.maxY - 24))
            panel.makeKeyAndOrderFront(nil)
        }
    }

    @objc private func rebuildWindow() {
        guard let renderer else { return }
        window?.close()
        // The first screen is the main display from System Settings; NSScreen.main follows focus.
        window = NSScreen.screens.first.map { GlowWindow(screen: $0, renderer: renderer, state: state) }
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let elapsed = now - lastTick
        let dt = Float(min(0.1, elapsed))
        lastTick = now

        sinceRefresh += elapsed
        if sinceRefresh >= 1 {
            if settings.enabled, !demo { audio.refresh(elapsed: sinceRefresh) } else { audio.stop() }
            sinceRefresh = 0
            showStatus()
        }

        var levels: Levels?
        if audio.status == .listening {
            levels = audio.latest(delay: settings.delay).map {
                analyzer.process($0, sampleRate: audio.sampleRate, dt: dt)
            }
            if levels?.beat == true { log.debug("beat") }
        } else if demo || settingsAreOpen {
            // With the panel open and nothing playing, a made-up beat shows what the sliders do.
            previewTime += dt
            levels = Preview.levels(at: previewTime, dt: dt)
        }
        state.advance(levels, dt: dt)
        window?.refreshVisibility()
    }

    private func showStatus() {
        let status = switch audio.status {
        case _ where demo: "Playing a demo beat"
        case .idle: settingsAreOpen ? "Waiting for Spotify, showing a preview" : "Waiting for Spotify"
        case .listening: "Synced to Spotify"
        case .silent: "Spotify is playing, but no sound is reaching Afterglow"
        case .failed(let code): "Couldn't listen to Spotify (error \(code))"
        }
        // Assigning an equal value would still redraw the panel.
        if settings.status != status { settings.status = status }
        let needsPermission = audio.status == .silent
        if settings.needsPermission != needsPermission { settings.needsPermission = needsPermission }
        item?.button?.appearsDisabled = !settings.enabled
    }

    private static func openPrivacy() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        else { return }
        NSWorkspace.shared.open(url)
    }

    /// The app icon as a menu bar glyph: a notched screen, lit most of the way round.
    private static func menuBarImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
            let r = NSRect(x: 1.75, y: 3.25, width: 14.5, height: 11.5)
            let path = NSBezierPath()
            path.move(to: NSPoint(x: r.midX - 2.5, y: r.minY))
            path.line(to: NSPoint(x: r.midX - 2.5, y: r.minY + 2))
            path.line(to: NSPoint(x: r.midX + 2.5, y: r.minY + 2))
            path.line(to: NSPoint(x: r.midX + 2.5, y: r.minY))
            let corners = [NSPoint(x: r.maxX, y: r.minY), NSPoint(x: r.maxX, y: r.maxY),
                           NSPoint(x: r.minX, y: r.maxY), NSPoint(x: r.minX, y: r.minY)]
            for (index, corner) in corners.enumerated() {
                let next = index + 1 < corners.count ? corners[index + 1] : NSPoint(x: r.midX - 2.5, y: r.minY)
                path.appendArc(from: corner, to: next, radius: 2.8)
            }
            path.close()
            path.lineWidth = 1.5
            path.lineJoinStyle = .round
            NSColor.black.withAlphaComponent(0.4).setStroke()
            path.stroke()
            // The lit part: everything but the lower left corner.
            let clip = NSBezierPath()
            clip.move(to: NSPoint(x: 0, y: 0))
            clip.line(to: NSPoint(x: 18, y: 0))
            clip.line(to: NSPoint(x: 18, y: 18))
            clip.line(to: NSPoint(x: 10, y: 18))
            clip.line(to: NSPoint(x: 0, y: 7))
            clip.close()
            clip.addClip()
            NSColor.black.setStroke()
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }
}
