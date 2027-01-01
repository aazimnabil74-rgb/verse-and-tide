import Foundation

enum Prefs {
    static let lyricOffset = "lyricOffset"       // seconds; positive = lyrics appear earlier
    static let lyricSize = "lyricSize"           // points
    static let karaoke = "karaoke"               // fill the active line as it's sung
    static let menuBarLyrics = "menuBarLyrics"   // show the current line in the menu bar
    static let widgetSize = "widgetSize"
    static let widgetOnDesktop = "widgetOnDesktop"
    static let widgetOpen = "widgetOpen"
    static let ambientEnabled = "ambientEnabled"   // full-screen Now Playing when idle
    static let ambientDelay = "ambientDelay"       // seconds of idle before it appears
    static let batterySaver = "batterySaver"       // BatterySaver.Mode
    static let keyboardLight = "keyboardLight"         // keyboard backlight follows the music
    static let keyboardLightStyle = "keyboardLightStyle"
    static let keyboardLightMax = "keyboardLightMax"   // 0...1
}

extension Array where Element == LyricLine {
    func activeIndex(at position: Double) -> Int? {
        lastIndex(where: { $0.time <= position })
    }
}
