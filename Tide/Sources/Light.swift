import AppKit
import ObjectiveC

/// The MacBook's built-in keyboard backlight, through the system's private CoreBrightness framework
/// (Apple has no public API). Returns nil on Macs without one.
final class KeyboardBacklight {
    private typealias Get = @convention(c) (NSObject, Selector, UInt64) -> Float
    private typealias Set = @convention(c) (NSObject, Selector, Float, Int32, Bool, UInt64) -> Bool
    private let client: NSObject
    private let keyboard: UInt64
    private let getter = NSSelectorFromString("brightnessForKeyboard:")
    private let setter = NSSelectorFromString("setBrightness:fadeSpeed:commit:forKeyboard:")

    init?() {
        let ids = NSSelectorFromString("copyKeyboardBacklightIDs")
        guard dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW) != nil,
              let type = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { return nil }
        let client = type.init()
        guard client.responds(to: ids), client.responds(to: getter), client.responds(to: setter),
              let first = (client.perform(ids)?.takeRetainedValue() as? [NSNumber])?.first else { return nil }
        self.client = client
        keyboard = first.uint64Value
    }

    var brightness: Float { unsafeBitCast(client.method(for: getter), to: Get.self)(client, getter, keyboard) }

    /// `save: false` leaves the user's stored brightness alone.
    func set(_ value: Float, save: Bool = false) {
        _ = unsafeBitCast(client.method(for: setter), to: Set.self)(
            client, setter, min(max(value, 0), 1), 0, save, keyboard)
    }
}

/// Turns key presses into waves on the keyboard light, off the main thread.
final class WaveEngine: @unchecked Sendable {
    struct Options: Equatable {
        var on = true
        var brightness: Float = 1
        var pace = 1.0
    }

    private let light: KeyboardBacklight
    private let queue = DispatchQueue(label: "tide.light", qos: .userInteractive)
    // Everything below is used on `queue` only.
    private var options = Options(on: false)
    private var timer: DispatchSourceTimer?
    private var interval = 0
    private var wave = TypingWave()
    private var lastTick = Date()
    private var lastCheck = Date.distantPast
    private var written: Float = -1
    private var original: Float = 0
    private var verseHasLight = false
    private static let savedKey = "keyboardLightOriginal"
    private static let verse = "local.verse.lyrics"

    init(light: KeyboardBacklight) {
        self.light = light
        // If Tide was killed last time, put the light back first.
        if let saved = UserDefaults.standard.object(forKey: Self.savedKey) as? Double {
            light.set(Float(saved), save: true)
            UserDefaults.standard.removeObject(forKey: Self.savedKey)
        }
    }

    func apply(_ new: Options) {
        queue.async { [self] in
            options = new
            guard new.on else { return finish() }
            if timer == nil {
                original = (Self.fromVerse(Self.savedKey) as? NSNumber)?.floatValue ?? light.brightness
                UserDefaults.standard.set(Double(original), forKey: Self.savedKey)
                written = -1
                wave = TypingWave()
                lastTick = Date()
            }
            tick()
        }
    }

    func stopAndWait() { queue.sync { finish() } }

    private func finish() {
        guard timer != nil else { return }
        timer?.cancel()
        timer = nil
        interval = 0
        if !verseHasLight { light.set(original, save: true) }
        UserDefaults.standard.removeObject(forKey: Self.savedKey)
    }

    private func tick() {
        let now = Date()
        let dt = min(now.timeIntervalSince(lastTick), 0.25)
        lastTick = now

        if now.timeIntervalSince(lastCheck) > 0.5 {
            lastCheck = now
            verseHasLight = (Self.fromVerse("keyboardLightBusy") as? NSNumber)?.boolValue ?? false
            // Something else changed the light (Verse just finished, or the system dimmed it): take it back.
            if !verseHasLight, wave.isCalm, abs(light.brightness - written) > 0.02 { written = -1 }
        }

        let value = wave.step(keyPresses: TypingWave.keyPresses(), dt: dt * options.pace) * options.brightness
        if verseHasLight {
            written = -1
        } else if abs(value - written) > 0.006 {
            light.set(value)
            written = value
        }
        // Full speed only while a wave is moving.
        setInterval(wave.isCalm || verseHasLight ? 100 : 25)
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

    /// Verse pulses the same light to music; it publishes when it's doing so.
    private static func fromVerse(_ key: String) -> Any? {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: verse).isEmpty else { return nil }
        CFPreferencesAppSynchronize(verse as CFString)
        return CFPreferencesCopyAppValue(key as CFString, verse as CFString)
    }
}
