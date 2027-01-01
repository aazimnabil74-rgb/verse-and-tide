import AppKit
import ObjectiveC

/// The MacBook's built-in keyboard backlight.
/// Apple has no public API for it, so this uses the system's private CoreBrightness framework and
/// simply reports "unavailable" (init returns nil) if that ever changes or the Mac has no backlight.
final class KeyboardBacklight {
    private typealias Get = @convention(c) (NSObject, Selector, UInt64) -> Float
    private typealias Set = @convention(c) (NSObject, Selector, Float, Int32, Bool, UInt64) -> Bool

    private let client: NSObject
    private let keyboard: UInt64
    private let getSelector = NSSelectorFromString("brightnessForKeyboard:")
    private let setSelector = NSSelectorFromString("setBrightness:fadeSpeed:commit:forKeyboard:")

    init?() {
        let idsSelector = NSSelectorFromString("copyKeyboardBacklightIDs")
        guard dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW) != nil,
              let type = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { return nil }
        let client = type.init()
        guard client.responds(to: idsSelector), client.responds(to: getSelector), client.responds(to: setSelector),
              let ids = client.perform(idsSelector)?.takeRetainedValue() as? [NSNumber],
              let first = ids.first else { return nil }
        self.client = client
        keyboard = first.uint64Value
    }

    var brightness: Float {
        unsafeBitCast(client.method(for: getSelector), to: Get.self)(client, getSelector, keyboard)
    }

    /// `save: false` leaves the user's stored brightness alone.
    func set(_ value: Float, save: Bool = false) {
        _ = unsafeBitCast(client.method(for: setSelector), to: Set.self)(
            client, setSelector, min(max(value, 0), 1), 0, save, keyboard)
    }
}

/// Listens to Spotify and drives the light, off the main thread.
private final class LightEngine: @unchecked Sendable {
    enum Health { case stopped, starting, hearing, silent, failed }

    struct Options: Equatable {
        var music = false
        var style = BeatDetector.Style.beat
        var maxLevel: Float = 1
        var saving = false
    }

    private struct Shared {
        var options = Options()
        var target: Float = 0
        var lastSound = Date.distantPast
        var health = Health.stopped
        var tapStarted = Date()
        var openingTap = false
    }

    private let light: KeyboardBacklight
    private let queue = DispatchQueue(label: "verse.keyboard-light", qos: .userInteractive)
    /// Separate, because opening the tap waits while macOS asks for permission.
    private let tapQueue = DispatchQueue(label: "verse.keyboard-light.tap")
    private let lock = NSLock()
    private var shared = Shared()          // guarded by lock

    private var tap: AnyObject?            // tapQueue only
    // The rest: queue only.
    private var timer: DispatchSourceTimer?
    private var interval = 0
    private var listening = false
    private var busy = false
    private var written: Float = -1
    private var original: Float = 0
    private static let savedKey = "keyboardLightOriginal"
    /// True while the light is pulsing, so the Tide app (typing waves) knows to wait its turn.
    private static let busyKey = "keyboardLightBusy"

    init(light: KeyboardBacklight) {
        self.light = light
        UserDefaults.standard.removeObject(forKey: Self.busyKey)
        // If Verse was killed while driving the light, put it back first.
        if let saved = UserDefaults.standard.object(forKey: Self.savedKey) as? Double {
            light.set(Float(saved), save: true)
            UserDefaults.standard.removeObject(forKey: Self.savedKey)
        }
    }

    var health: Health { lock.withLock { shared.health } }

    func apply(_ options: Options) {
        let changed = lock.withLock { () -> Bool in
            defer { shared.options = options }
            return shared.options != options
        }
        if changed { queue.async { self.update(options) } }
    }

    func stopAndWait() { queue.sync { finish() } }

    private func update(_ options: Options) {
        if options.music != listening {
            listening = options.music
            if listening {
                lock.withLock { shared.health = .starting; shared.target = 0; shared.lastSound = .distantPast }
                reopenTap()
            } else {
                lock.withLock { shared.health = .stopped }
                tapQueue.async { self.closeTap() }
            }
        }
        guard options.music else { return finish() }
        if timer == nil {
            original = Self.tideOriginal ?? light.brightness
            UserDefaults.standard.set(Double(original), forKey: Self.savedKey)
            written = -1
        }
        tick()
    }

    private func finish() {
        guard timer != nil else { return }
        timer?.cancel()
        timer = nil
        interval = 0
        setBusy(false)
        light.set(original, save: true)
        UserDefaults.standard.removeObject(forKey: Self.savedKey)
    }

    /// If Tide is running, the light shows its wave, so ask it for the user's own brightness instead.
    private static var tideOriginal: Float? {
        let tide = "local.tide.keyboard"
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: tide).isEmpty else { return nil }
        CFPreferencesAppSynchronize(tide as CFString)
        return (CFPreferencesCopyAppValue(savedKey as CFString, tide as CFString) as? NSNumber)?.floatValue
    }

    private func setBusy(_ new: Bool) {
        guard new != busy else { return }
        busy = new
        UserDefaults.standard.set(new, forKey: Self.busyKey)
    }

    private func setInterval(_ milliseconds: Int) {
        guard milliseconds != interval else { return }
        interval = milliseconds
        timer?.cancel()
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + .milliseconds(milliseconds), repeating: .milliseconds(milliseconds),
                   leeway: .milliseconds(milliseconds / 10))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    private func tick() {
        let now = Date()
        let state = lock.withLock { shared }
        let options = state.options
        let hearing = options.music && now.timeIntervalSince(state.lastSound) < 2

        setBusy(hearing)

        // With nothing to show, leave the keyboard at the user's own brightness.
        let value = hearing ? state.target * options.maxLevel : original
        if abs(value - written) > 0.008 || (value == original && written != original) {
            light.set(value)
            written = value
        }

        if options.music { checkSound(hearing: hearing, state: state, now: now) }

        // Full speed only while something is moving.
        setInterval(hearing ? (options.saving ? 50 : 25) : 100)
    }

    private func checkSound(hearing: Bool, state: Shared, now: Date) {
        if hearing {
            lock.withLock { shared.health = .hearing }
        } else if !state.openingTap {
            // Reconnect now and then: permission may have just been granted, Spotify restarted,
            // or the output device changed.
            let waited = now.timeIntervalSince(state.tapStarted)
            if waited > 4 { lock.withLock { if shared.health != .failed { shared.health = .silent } } }
            if waited > 10 { reopenTap() }
        }
    }

    private func reopenTap() {
        lock.withLock { shared.openingTap = true }
        tapQueue.async {
            self.closeTap()
            if self.lock.withLock({ self.shared.options.music }) { self.openTap() }
            self.lock.withLock { self.shared.openingTap = false; self.shared.tapStarted = Date() }
        }
    }

    private func openTap() {
        guard #available(macOS 14.2, *) else { return }
        let newTap = SpotifyAudioTap()
        do {
            try newTap.start { [weak self] sampleRate in
                let detector = BeatDetector(sampleRate: sampleRate)
                return { samples, channels in
                    guard let self else { return }
                    detector.style = self.lock.withLock { self.shared.options.style }
                    var peak: Float = 0
                    var i = 0
                    while i + channels <= samples.count {
                        var mono: Float = 0
                        for c in 0..<channels { mono += samples[i + c] }
                        mono /= Float(channels)
                        peak = max(peak, abs(mono))
                        detector.process(mono)
                        i += channels
                    }
                    self.lock.withLock {
                        self.shared.target = detector.level
                        if peak > 0.0005 { self.shared.lastSound = Date() }
                    }
                }
            }
            tap = newTap
            lock.withLock { if shared.health == .failed { shared.health = .starting } }
        } catch {
            NSLog("Verse keyboard light: \(error)")
            lock.withLock { if shared.health != .stopped { shared.health = .failed } }
        }
    }

    private func closeTap() {
        if #available(macOS 14.2, *) { (tap as? SpotifyAudioTap)?.stop() }
        tap = nil
    }
}

/// Makes the keyboard light follow the music while Spotify is playing.
@MainActor
final class KeyboardLightController: ObservableObject {
    enum Status: Equatable { case unavailable, off, waiting, starting, synced, silent }

    @Published private(set) var status: Status = .off

    private var engine: LightEngine?
    private var timer: Timer?
    private weak var spotify: SpotifyController?

    func start(spotify: SpotifyController) {
        guard timer == nil else { return }
        self.spotify = spotify
        if #available(macOS 14.2, *), let light = KeyboardBacklight() { engine = LightEngine(light: light) }

        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t

        NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.engine?.stopAndWait() }
        }
    }

    private func tick() {
        guard let engine else { return setStatus(.unavailable) }
        let defaults = UserDefaults.standard
        let enabled = defaults.bool(forKey: Prefs.keyboardLight)
        let playing = spotify?.isPlaying == true

        engine.apply(LightEngine.Options(
            music: enabled && playing,
            style: BeatDetector.Style(rawValue: defaults.string(forKey: Prefs.keyboardLightStyle) ?? "") ?? .beat,
            maxLevel: Float(defaults.object(forKey: Prefs.keyboardLightMax) as? Double ?? 1),
            saving: BatterySaver.shared.active))

        if !enabled { setStatus(.off) }
        else if !playing { setStatus(.waiting) }
        else {
            switch engine.health {
            case .hearing: setStatus(.synced)
            case .silent, .failed: setStatus(.silent)
            case .starting, .stopped: setStatus(.starting)
            }
        }
    }

    private func setStatus(_ new: Status) { if status != new { status = new } }

    static func openAudioSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }
}
