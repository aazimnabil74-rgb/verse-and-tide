import SwiftUI
import AppKit

@main
struct VerseApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    // Plain constants on purpose: as @StateObject, every lyric line would rebuild the whole app, menus included.
    // Each view observes just what it needs.
    private let spotify = SpotifyController()
    private let nowPlaying = NowPlayingModel()
    private let ambient = AmbientController()
    private let keyboardLight = KeyboardLightController()

    var body: some Scene {
        WindowGroup("Verse", id: "main") {
            ContentView()
                .environmentObject(spotify)
                .environmentObject(nowPlaying)
                .environmentObject(ambient)
                .onAppear { start() }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1000, height: 640)
        .commands { PlaybackCommands(spotify: spotify, ambient: ambient) }

        Window("Verse Widget", id: "widget") {
            WidgetView()
                .environmentObject(spotify)
                .environmentObject(nowPlaying)
                .onAppear { start() }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.topTrailing)

        MenuBarExtra {
            MenuBarPanel()
                .environmentObject(spotify)
                .environmentObject(nowPlaying)
                .environmentObject(ambient)
                .environmentObject(keyboardLight)
        } label: {
            MenuBarLabel(spotify: spotify, nowPlaying: nowPlaying, ambient: ambient, keyboardLight: keyboardLight)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(ambient)
                .environmentObject(keyboardLight)
        }
    }

    private func start() {
        nowPlaying.bind(to: spotify)
        spotify.start()
        ambient.start(spotify: spotify, nowPlaying: nowPlaying)
        keyboardLight.start(spotify: spotify)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Needed when launched with `swift run` (no .app bundle).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    // Keep running in the menu bar (and the widget) after the main window closes.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
