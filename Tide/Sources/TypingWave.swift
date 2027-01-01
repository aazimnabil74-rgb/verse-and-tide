import CoreGraphics
import Foundation

/// A glow that rolls in when you type and drains away slowly, like waves on a beach.
/// It only knows how many keys were pressed, never which ones, so it needs no permission.
struct TypingWave {
    /// Brightness between waves: a faint shimmer, so the keys stay visible in the dark.
    static let rest: Float = 0.06

    private var push: Double = 0    // fresh energy from key presses
    private var water: Double = 0   // how far up the beach the wave is
    private var clock: Double = 0
    private var lastCount: UInt32?

    /// True once the wave has fully drained.
    var isCalm: Bool { water < 0.01 && push < 0.01 }

    static func keyPresses() -> UInt32 {
        CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown)
    }

    /// Advances by `dt` seconds and returns the light level, 0...1.
    mutating func step(keyPresses count: UInt32, dt: Double) -> Float {
        if let lastCount, count != lastCount {
            if isCalm { clock = 0 }     // every new wave starts by rolling in
            push = 1
        }
        lastCount = count
        clock += dt
        push *= exp(-dt / 0.55)

        // Rolls in quickly, drains slowly.
        let speed = push > water ? 0.14 : 0.95
        water += (push - water) * (1 - exp(-dt / speed))
        if water < 0.004 { water = 0 }

        // Keep typing and it swells and dips instead of sitting at full.
        let swell = 0.8 + 0.2 * cos(2 * .pi * clock / 2.4)
        return Self.rest + (1 - Self.rest) * Float(min(1, water * 1.25) * swell)
    }
}
