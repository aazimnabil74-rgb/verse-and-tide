import SwiftUI
import AppKit
import ServiceManagement

// MARK: - Menu bar

/// What shows in the menu bar itself: the line being sung, or an icon.
struct MenuBarLabel: View {
    @ObservedObject var spotify: SpotifyController
    @ObservedObject var nowPlaying: NowPlayingModel
    @ObservedObject var ambient: AmbientController
    let keyboardLight: KeyboardLightController
    @AppStorage(Prefs.menuBarLyrics) private var showLyrics = true

    var body: some View {
        Group {
            if showLyrics, !nowPlaying.currentLine.isEmpty {
                Text(Self.truncate(nowPlaying.currentLine, to: 48))
            } else {
                Image(systemName: "quote.bubble.fill")
            }
        }
        .onAppear {
            nowPlaying.bind(to: spotify)
            spotify.start()
            ambient.start(spotify: spotify, nowPlaying: nowPlaying)
            keyboardLight.start(spotify: spotify)
        }
    }

    static func truncate(_ s: String, to n: Int) -> String {
        s.count <= n ? s : String(s.prefix(n - 1)) + "…"
    }
}

/// The panel that drops down from the menu bar.
struct MenuBarPanel: View {
    @Environment(\.openWindow) private var openWindow
    @EnvironmentObject private var ambient: AmbientController
    @EnvironmentObject private var keyboardLight: KeyboardLightController
    @AppStorage(Prefs.menuBarLyrics) private var showLyrics = true
    @AppStorage(Prefs.keyboardLight) private var keyboardLightOn = false
    @AppStorage(Prefs.batterySaver) private var batterySaver: BatterySaver.Mode = .auto
    @ObservedObject private var saver = BatterySaver.shared

    var body: some View {
        VStack(spacing: 10) {
            NowPlayingCard(size: .medium)

            HStack(spacing: 8) {
                panelButton("Open Verse", "macwindow") {
                    openWindow(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                panelButton("Widget", "rectangle.on.rectangle") { openWindow(id: "widget") }
                panelButton("Full Screen", "play.display") { ambient.show() }
                SettingsLink {
                    Label("Settings", systemImage: "gearshape")
                        .frame(maxWidth: .infinity)
                }
                .simultaneousGesture(TapGesture().onEnded { NSApp.activate(ignoringOtherApps: true) })
            }
            .controlSize(.regular)

            HStack {
                Toggle("Lyrics in menu bar", isOn: $showLyrics)
                    .toggleStyle(.switch)
                    .controlSize(.mini)
                if keyboardLight.status != .unavailable {
                    Toggle("Keyboard light sync", isOn: $keyboardLightOn)
                        .toggleStyle(.switch)
                        .controlSize(.mini)
                        .padding(.leading, 8)
                }
                Spacer()
                Button("Quit Verse") { NSApp.terminate(nil) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: 11))
            .padding(.horizontal, 4)

            HStack(spacing: 6) {
                Image(systemName: "leaf.fill").foregroundStyle(saver.active ? .green : .secondary)
                Text("Battery saver")
                Picker("Battery saver", selection: $batterySaver) {
                    ForEach(BatterySaver.Mode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)
            }
            .font(.system(size: 11))
            .padding(.horizontal, 4)
        }
        .tracksWindowVisibility()
        .padding(10)
        .frame(width: 420)
    }

    private func panelButton(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).frame(maxWidth: .infinity)
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @AppStorage(Prefs.lyricSize) private var lyricSize = 30.0
    @AppStorage(Prefs.lyricOffset) private var lyricOffset = 0.0
    @AppStorage(Prefs.karaoke) private var karaoke = true
    @AppStorage(Prefs.menuBarLyrics) private var menuBarLyrics = true
    @AppStorage(Prefs.widgetSize) private var widgetSize: WidgetSize = .medium
    @AppStorage(Prefs.widgetOnDesktop) private var widgetOnDesktop = true
    @AppStorage(Prefs.ambientEnabled) private var ambientEnabled = true
    @AppStorage(Prefs.ambientDelay) private var ambientDelay = 60.0
    @AppStorage(Prefs.batterySaver) private var batterySaver: BatterySaver.Mode = .auto
    @ObservedObject private var saver = BatterySaver.shared
    @AppStorage(Prefs.keyboardLight) private var keyboardLightOn = false
    @AppStorage(Prefs.keyboardLightStyle) private var keyboardLightStyle: BeatDetector.Style = .beat
    @AppStorage(Prefs.keyboardLightMax) private var keyboardLightMax = 1.0
    @EnvironmentObject private var ambient: AmbientController
    @EnvironmentObject private var keyboardLight: KeyboardLightController
    @State private var launchAtLogin = false
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Lyrics") {
                LabeledContent("Text size") {
                    HStack {
                        Slider(value: $lyricSize, in: 22...48, step: 1)
                        Text("\(Int(lyricSize)) pt").monospacedDigit().frame(width: 44, alignment: .trailing)
                    }
                }
                Toggle("Karaoke fill on the line being sung", isOn: $karaoke)
                LabeledContent("Timing") {
                    HStack {
                        Text(offsetDescription(lyricOffset)).foregroundStyle(.secondary)
                        Stepper("", value: $lyricOffset, in: -5...5, step: 0.25).labelsHidden()
                        Button("Reset") { lyricOffset = 0 }.disabled(lyricOffset == 0)
                    }
                }
                Text("Tip: ⌘[ and ⌘] nudge the timing while a song plays.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Widget") {
                Picker("Size", selection: $widgetSize) {
                    ForEach(WidgetSize.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Stay on the desktop, behind windows", isOn: $widgetOnDesktop)
            }

            Section("Now Playing Screen") {
                Toggle("Go full screen when the Mac is idle and music is playing", isOn: $ambientEnabled)
                Picker("Start after", selection: $ambientDelay) {
                    Text("30 seconds").tag(30.0)
                    Text("1 minute").tag(60.0)
                    Text("2 minutes").tag(120.0)
                    Text("5 minutes").tag(300.0)
                }
                .disabled(!ambientEnabled)
                HStack {
                    Text("Move the mouse or press a key to exit. Shortcut: ⇧⌘F")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Preview") { ambient.show() }
                }
            }

            Section("Battery Saver") {
                Picker("Save battery", selection: $batterySaver) {
                    ForEach(BatterySaver.Mode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Label(saver.active ? "Saving now" : "Not saving right now", systemImage: "leaf.fill")
                    .foregroundStyle(saver.active ? .green : .secondary)
                Text("Keeps the background still, turns off the karaoke fill and blur, and checks Spotify less often. Lyrics and the keyboard light keep working. \"On battery\" also covers Low Power Mode.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section("Keyboard Light") {
                if keyboardLight.status == .unavailable {
                    Text("This Mac has no keyboard light that Verse can control.").foregroundStyle(.secondary)
                } else {
                    Toggle("Match the keyboard light to the music", isOn: $keyboardLightOn)
                    Group {
                        Picker("Style", selection: $keyboardLightStyle) {
                            ForEach(BeatDetector.Style.allCases) { Text($0.title).tag($0) }
                        }
                    }
                    .disabled(!keyboardLightOn)
                    LabeledContent("Brightness") { Slider(value: $keyboardLightMax, in: 0.2...1) }
                        .disabled(!keyboardLightOn)
                    HStack {
                        Text(keyboardLightHelp).font(.caption).foregroundStyle(.secondary)
                        if keyboardLight.status == .silent {
                            Spacer()
                            Button("Open Settings") { KeyboardLightController.openAudioSettings() }
                        }
                    }
                }
            }

            Section("Menu Bar") {
                Toggle("Show the current lyric in the menu bar", isOn: $menuBarLyrics)
            }

            Section("General") {
                Toggle("Open Verse when you log in", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        if enabled != (SMAppService.mainApp.status == .enabled) { setLaunchAtLogin(enabled) }
                    }
                    .onAppear { launchAtLogin = SMAppService.mainApp.status == .enabled }
                if let loginError {
                    Text(loginError).font(.caption).foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 620)   // scrolls, so it fits a MacBook screen
    }

    private var keyboardLightHelp: String {
        switch keyboardLight.status {
        case .synced: "In sync with Spotify."
        case .starting: "Connecting to Spotify's sound…"
        case .silent: "Can't hear Spotify. Allow Verse under System Audio Recording, and check that Spotify is playing on this Mac with its volume up."
        case .waiting: "Starts when Spotify plays. Your normal brightness comes back when it stops."
        case .off, .unavailable: "Verse listens to Spotify's sound only, never the microphone, and saves nothing."
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "Couldn't change this: \(error.localizedDescription)"
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
}

// MARK: - Menu commands & keyboard shortcuts

struct PlaybackCommands: Commands {
    @ObservedObject var spotify: SpotifyController
    @ObservedObject var ambient: AmbientController
    @AppStorage(Prefs.lyricOffset) private var lyricOffset = 0.0
    @AppStorage(Prefs.lyricSize) private var lyricSize = 30.0

    var body: some Commands {
        CommandMenu("Playback") {
            Button(spotify.isPlaying ? "Pause" : "Play") { spotify.playPause() }
                .keyboardShortcut(.space, modifiers: [])
            Button("Next Track") { spotify.next() }
                .keyboardShortcut(.rightArrow, modifiers: .command)
            Button("Previous Track") { spotify.previous() }
                .keyboardShortcut(.leftArrow, modifiers: .command)
            Divider()
            Button("Skip Forward 10s") { spotify.seek(to: spotify.position() + 10) }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            Button("Skip Back 10s") { spotify.seek(to: spotify.position() - 10) }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
        }
        CommandMenu("Lyrics") {
            Button("Show Lyrics Earlier") { lyricOffset = min(lyricOffset + 0.25, 5) }
                .keyboardShortcut("[", modifiers: .command)
            Button("Show Lyrics Later") { lyricOffset = max(lyricOffset - 0.25, -5) }
                .keyboardShortcut("]", modifiers: .command)
            Button("Reset Timing") { lyricOffset = 0 }
                .keyboardShortcut("0", modifiers: [.command, .option])
            Divider()
            Button("Bigger Text") { lyricSize = min(lyricSize + 2, 48) }
                .keyboardShortcut("+", modifiers: .command)
            Button("Smaller Text") { lyricSize = max(lyricSize - 2, 22) }
                .keyboardShortcut("-", modifiers: .command)
        }
        CommandGroup(after: .windowArrangement) {
            ShowWidgetButton()
            Button("Full-Screen Now Playing") { ambient.toggle() }
                .keyboardShortcut("f", modifiers: [.command, .shift])
        }
    }
}
