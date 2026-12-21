import AfterglowCore
import AppKit
import OSLog

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let demo: Bool
    private let state = GlowState()
    private let audio: AppAudio
    private let log = Logger(subsystem: "wtf.cryo.afterglow", category: "beat")
    private var analyzer = BeatAnalyzer()
    private var renderer: GlowRenderer?
    private var window: GlowWindow?
    private var artwork: SpotifyArtwork?
    private var item: NSStatusItem?
    private var frameTimer: Timer?
    private var lastTick = CACurrentMediaTime()
    private var sinceRefresh: TimeInterval = 1
    private var demoTime: Float = 0

    init(demo: Bool, bundleID: String) {
        self.demo = demo
        audio = AppAudio(bundleID: bundleID)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let renderer = GlowRenderer() else {
            NSLog("Afterglow: no Metal device")
            NSApp.terminate(nil)
            return
        }
        self.renderer = renderer
        let saved = UserDefaults.standard
        state.palette = saved.string(forKey: "palette").flatMap(Palette.init)
        state.brightness = saved.object(forKey: "brightness") as? Float ?? 1

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "light.max", accessibilityDescription: "Afterglow")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        self.item = item

        rebuildWindow()
        if !demo { artwork = SpotifyArtwork { [state] in state.albumColors = $0 } }
        NotificationCenter.default.addObserver(
            self, selector: #selector(rebuildWindow),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)

        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 0.002
        RunLoop.main.add(timer, forMode: .common)
        frameTimer = timer
    }

    func applicationWillTerminate(_ notification: Notification) { audio.stop() }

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

        if demo {
            demoTime += dt
            state.advance(Preview.levels(at: demoTime, dt: dt), dt: dt)
        } else {
            sinceRefresh += elapsed
            if sinceRefresh >= 1 {
                if state.enabled { audio.refresh(elapsed: sinceRefresh) } else { audio.stop() }
                sinceRefresh = 0
            }
            let levels = audio.status == .listening
                ? audio.latest().map { analyzer.process($0, sampleRate: audio.sampleRate, dt: dt) } : nil
            if levels?.beat == true { log.debug("beat") }
            state.advance(levels, dt: dt)
        }
        window?.refreshVisibility()
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let status = switch audio.status {
        case _ where demo: "Demo beat"
        case _ where !state.enabled: "Off"
        case .idle: "Waiting for Spotify"
        case .listening: "Synced to Spotify"
        case .silent: "Spotify is playing, but no sound is reaching Afterglow"
        case .failed(let code): "Couldn't listen to Spotify (\(code))"
        }
        menu.addItem(withTitle: status, action: nil, keyEquivalent: "")
        if case .silent = audio.status { add(menu, "Allow System Audio Recording…", #selector(openPrivacy)) }
        menu.addItem(.separator())
        add(menu, "Glow", #selector(toggle), checked: state.enabled)
        menu.addItem(.separator())
        add(menu, "Match Album Art", #selector(pickPalette), checked: state.palette == nil)
        for palette in Palette.allCases {
            add(menu, palette.rawValue, #selector(pickPalette), checked: palette == state.palette, value: palette.rawValue)
        }
        menu.addItem(.separator())
        for (title, value) in [("Dim", Float(0.55)), ("Normal", 1), ("Bright", 1.6)] {
            add(menu, title, #selector(pickBrightness), checked: value == state.brightness, value: value)
        }
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Afterglow", action: #selector(NSApplication.terminate), keyEquivalent: "q")
    }

    private func add(_ menu: NSMenu, _ title: String, _ action: Selector, checked: Bool = false, value: Any? = nil) {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = checked ? .on : .off
        item.representedObject = value
        menu.addItem(item)
    }

    @objc private func toggle() { state.enabled.toggle() }

    @objc private func pickPalette(_ sender: NSMenuItem) {
        state.palette = (sender.representedObject as? String).flatMap(Palette.init)
        UserDefaults.standard.set(state.palette?.rawValue, forKey: "palette")
    }

    @objc private func pickBrightness(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? Float else { return }
        state.brightness = value
        UserDefaults.standard.set(value, forKey: "brightness")
    }

    @objc private func openPrivacy() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        else { return }
        NSWorkspace.shared.open(url)
    }
}
