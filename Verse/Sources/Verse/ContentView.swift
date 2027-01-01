import SwiftUI
import AppKit

struct ContentView: View {
    @EnvironmentObject private var spotify: SpotifyController
    @EnvironmentObject private var nowPlaying: NowPlayingModel
    @EnvironmentObject private var ambient: AmbientController
    @Environment(\.openWindow) private var openWindow
    @AppStorage(Prefs.lyricOffset) private var lyricOffset = 0.0
    @AppStorage(Prefs.widgetOpen) private var widgetOpen = false
    @State private var pinned = false
    @State private var hud: String?
    @State private var hudTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            AmbientBackdrop(image: nowPlaying.backdrop)
                .ignoresSafeArea()

            Group {
                if spotify.status == .ready, let track = spotify.track {
                    HStack(alignment: .center, spacing: 56) {
                        PlayerPanel(track: track)
                            .frame(width: 300)
                        LyricsPanel()
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    .padding(.horizontal, 48)
                    .padding(.top, 44)
                    .padding(.bottom, 28)
                    .transition(.opacity)
                } else {
                    StatusView()
                        .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.4), value: spotify.status)
            .animation(.easeInOut(duration: 0.4), value: spotify.track == nil)
        }
        .overlay(alignment: .topTrailing) { toolbar }
        .overlay(alignment: .top) {
            if let hud {
                Text(hud)
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial, in: Capsule())
                    .foregroundStyle(.white)
                    .padding(.top, 14)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.8), value: hud)
        .onChange(of: lyricOffset) { _, new in showHUD(offsetDescription(new)) }
        .onAppear {
            if widgetOpen { openWindow(id: "widget") }
        }
        .frame(minWidth: 820, minHeight: 520)
        .tracksWindowVisibility()
        .preferredColorScheme(.dark)
    }

    private var toolbar: some View {
        HStack(spacing: 8) {
            Button { ambient.show() } label: {
                CircleIcon(symbol: "play.display")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.6))
            .help("Full-screen Now Playing (⇧⌘F)")
            ShowWidgetButton(compact: true)
            Button {
                pinned.toggle()
                NSApp.windows
                    .filter { $0.title != "Verse Widget" }
                    .forEach { $0.level = pinned ? .floating : .normal }
            } label: {
                CircleIcon(symbol: pinned ? "pin.fill" : "pin")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(pinned ? 1 : 0.6))
            .help(pinned ? "Unpin from top" : "Keep window on top")
            SettingsLink {
                CircleIcon(symbol: "gearshape")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.6))
            .help("Settings")
        }
        .padding(12)
    }

    private func showHUD(_ text: String) {
        hud = text
        hudTask?.cancel()
        hudTask = Task {
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            if !Task.isCancelled { hud = nil }
        }
    }
}

func offsetDescription(_ offset: Double) -> String {
    if abs(offset) < 0.001 { return "Lyrics timing: in sync" }
    let amount = String(format: "%.2gs", abs(offset))
    return offset > 0 ? "Lyrics \(amount) earlier" : "Lyrics \(amount) later"
}

struct CircleIcon: View {
    let symbol: String
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: 12, weight: .semibold))
            .frame(width: 28, height: 28)
            .background(.black.opacity(0.25), in: Circle())
            .contentShape(Circle())
    }
}

// MARK: - Ambient background

struct AmbientBackdrop: View {
    let image: NSImage?
    @EnvironmentObject private var spotify: SpotifyController
    @ObservedObject private var saver = BatterySaver.shared
    @Environment(\.windowVisible) private var visible

    var body: some View {
        MovingBackdrop(image: image, moving: spotify.isPlaying && visible && !saver.active)
            .background(.black)
            .overlay(LinearGradient(colors: [.black.opacity(0.15), .black.opacity(0.55)],
                                    startPoint: .top, endPoint: .bottom))
    }
}

// MARK: - Left panel: artwork, info, progress, controls

struct PlayerPanel: View {
    let track: Track
    @EnvironmentObject private var spotify: SpotifyController
    @EnvironmentObject private var nowPlaying: NowPlayingModel

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            artwork

            VStack(alignment: .leading, spacing: 5) {
                Text(track.title)
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                    .lineLimit(2)
                Text(track.artist)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.65))
                    .lineLimit(1)
                Text(track.album)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.4))
                    .lineLimit(1)
            }
            .foregroundStyle(.white)
            .id(track.id)
            .transition(.opacity.combined(with: .move(edge: .bottom)))

            ProgressBar(duration: track.duration, tint: nowPlaying.accent)

            HStack(spacing: 34) {
                ControlButton(symbol: "backward.fill", size: 20) { spotify.previous() }
                ControlButton(symbol: spotify.isPlaying ? "pause.fill" : "play.fill", size: 30) { spotify.playPause() }
                ControlButton(symbol: "forward.fill", size: 20) { spotify.next() }
            }
            .frame(maxWidth: .infinity)
        }
        .animation(.spring(duration: 0.5), value: track.id)
    }

    private var artwork: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(.white.opacity(0.08))
            if let image = nowPlaying.artwork {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: 64, weight: .light))
                    .foregroundStyle(.white.opacity(0.3))
            }
        }
        .frame(width: 300, height: 300)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(.white.opacity(0.12), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.45), radius: 30, y: 18)
        .scaleEffect(spotify.isPlaying ? 1 : 0.92)
        .animation(.spring(response: 0.5, dampingFraction: 0.7), value: spotify.isPlaying)
    }
}

struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size * 2, height: size * 2)
                .background(Circle().fill(.white.opacity(hovering ? 0.12 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(PressStyle())
        .foregroundStyle(.white)
        .onHover { hovering = $0 }
        .animation(.easeOut(duration: 0.15), value: hovering)
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

struct ProgressBar: View {
    let duration: Double
    let tint: Color
    @EnvironmentObject private var spotify: SpotifyController
    @State private var scrub: Double?
    @State private var hovering = false
    @ObservedObject private var saver = BatterySaver.shared
    @Environment(\.windowVisible) private var visible

    var body: some View {
        TimelineView(LiveSchedule(interval: saver.active ? 1 : 0.5, running: spotify.isPlaying && visible)) { _ in
            let pos = scrub ?? spotify.position()
            let fraction = duration > 0 ? min(max(pos / duration, 0), 1) : 0
            VStack(spacing: 6) {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.18))
                        Capsule().fill(tint)
                            .frame(width: geo.size.width * fraction)
                    }
                    .frame(height: hovering || scrub != nil ? 8 : 5)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in
                            scrub = min(max(v.location.x / geo.size.width, 0), 1) * duration
                        }
                        .onEnded { _ in
                            if let s = scrub { spotify.seek(to: s) }
                            scrub = nil
                        })
                }
                .frame(height: 14)
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.15), value: hovering)

                HStack {
                    Text(formatTime(pos))
                    Spacer()
                    Text("-" + formatTime(max(duration - pos, 0)))
                }
                .font(.system(size: 11, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(.white.opacity(0.55))
            }
        }
    }
}

func formatTime(_ s: Double) -> String {
    let total = Int(max(s, 0).rounded(.down))
    return String(format: "%d:%02d", total / 60, total % 60)
}

// MARK: - Right panel: lyrics

struct LyricsPanel: View {
    var scale: Double = 1
    var showCredit = true
    @EnvironmentObject private var spotify: SpotifyController
    @EnvironmentObject private var nowPlaying: NowPlayingModel

    var body: some View {
        Group {
            switch nowPlaying.lyrics {
            case .idle:
                Color.clear
            case .loading:
                Message(symbol: "text.quote", text: "Finding lyrics…", pulsing: true)
            case .loaded(.synced(let lines)):
                SyncedLyricsView(
                    lines: lines,
                    active: nowPlaying.activeIndex,
                    accent: nowPlaying.accent,
                    scale: scale,
                    onSeek: { spotify.seek(to: $0) }
                )
                .id(nowPlaying.trackID)
            case .loaded(.plain(let lines)):
                PlainLyricsView(lines: lines)
                    .id(nowPlaying.trackID)
            case .loaded(.instrumental):
                Message(symbol: "pianokeys", text: "Instrumental — just vibe.")
            case .loaded(.notFound):
                Message(symbol: "quote.bubble", text: "No lyrics found for this one.")
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if showCredit {
            Text("Lyrics via LRCLIB")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.white.opacity(0.3))
            }
        }
    }
}

struct SyncedLyricsView: View {
    let lines: [LyricLine]
    let active: Int?
    let accent: Color
    var scale: Double = 1
    let onSeek: (Double) -> Void
    @AppStorage(Prefs.lyricSize) private var storedLyricSize = 30.0
    private var lyricSize: Double { storedLyricSize * scale }
    @AppStorage(Prefs.karaoke) private var karaoke = true
    @State private var hovered: Int?
    @ObservedObject private var saver = BatterySaver.shared

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: lyricSize * 0.8) {
                    Color.clear.frame(height: 180 * scale)
                    ForEach(lines) { line in
                        row(line)
                    }
                    Color.clear.frame(height: 320 * scale)
                }
                .padding(.trailing, 24)
            }
            .mask(
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.18),
                    .init(color: .black, location: 0.78),
                    .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom)
            )
            .onAppear {
                if let active { proxy.scrollTo(active, anchor: UnitPoint(x: 0, y: 0.35)) }
            }
            .onChange(of: active) { old, new in
                guard let new else { return }
                // After a big seek, go straight there once the rows have settled.
                if let old, abs(new - old) > 2 {
                    DispatchQueue.main.async { proxy.scrollTo(new, anchor: UnitPoint(x: 0, y: 0.35)) }
                    return
                }
                withAnimation(saver.active ? nil : .spring(response: 0.7, dampingFraction: 0.9)) {
                    proxy.scrollTo(new, anchor: UnitPoint(x: 0, y: 0.35))
                }
            }
            .onChange(of: storedLyricSize) { _, _ in
                if let active { proxy.scrollTo(active, anchor: UnitPoint(x: 0, y: 0.35)) }
            }
        }
    }

    private func row(_ line: LyricLine) -> some View {
        let distance = active.map { abs(line.id - $0) } ?? 3
        return LyricRow(
            line: line,
            distance: min(distance, 5),   // further rows look the same, so they needn't update
            isPast: active.map { line.id < $0 } ?? false,
            isHovered: line.id == hovered,
            karaoke: karaoke && !saver.active,
            saving: saver.active,
            size: lyricSize,
            accent: accent,
            end: endTime(for: line),
            onHover: { inside in
                if inside { hovered = line.id } else if hovered == line.id { hovered = nil }
            },
            onTap: { onSeek(line.time) }
        )
        .equatable()
        .id(line.id)
    }

    /// When the sweep across a line should finish: the next line's start, capped by a reading-speed estimate.
    private func endTime(for line: LyricLine) -> Double {
        let next = line.id + 1 < lines.count ? lines[line.id + 1].time : line.time + 5
        return min(next, line.time + Double(line.text.count) * 0.11 + 1.0)
    }
}

/// One lyric. Equatable, so a new line only redraws the rows whose look changes, not the whole song.
struct LyricRow: View, Equatable {
    let line: LyricLine
    let distance: Int
    let isPast: Bool
    let isHovered: Bool
    let karaoke: Bool
    let saving: Bool
    let size: Double
    let accent: Color
    let end: Double
    let onHover: (Bool) -> Void
    let onTap: () -> Void

    nonisolated static func == (a: LyricRow, b: LyricRow) -> Bool {
        a.line.id == b.line.id && a.line.time == b.line.time && a.line.text == b.line.text
            && a.distance == b.distance && a.isPast == b.isPast && a.isHovered == b.isHovered
            && a.karaoke == b.karaoke && a.saving == b.saving && a.size == b.size
            && a.accent == b.accent && a.end == b.end
    }

    var body: some View {
        let isActive = distance == 0
        let text = line.text.isEmpty ? "♪" : line.text
        let font = Font.system(size: isActive ? size + 4 : size, weight: .bold, design: .rounded)

        Group {
            if isActive && karaoke {
                KaraokeText(text: text, font: font, accent: accent, start: line.time, end: end)
            } else {
                Text(text)
                    .font(font)
                    .foregroundStyle(isActive ? Color.white : Color.white.opacity(isHovered ? 0.75 : (isPast ? 0.28 : 0.38)))
            }
        }
        .blur(radius: isActive || isHovered || saving ? 0 : min(Double(distance) * 0.45, 2.2))
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .onHover(perform: onHover)
        .onTapGesture(perform: onTap)
        .animation(saving ? nil : .spring(response: 0.45, dampingFraction: 0.8), value: isActive)
        .animation(.easeOut(duration: 0.15), value: isHovered)
    }
}

/// Active lyric line with a soft left-to-right "being sung" fill.
struct KaraokeText: View {
    let text: String
    let font: Font
    let accent: Color
    let start: Double
    let end: Double
    @EnvironmentObject private var spotify: SpotifyController
    @Environment(\.windowVisible) private var visible
    @AppStorage(Prefs.lyricOffset) private var lyricOffset = 0.0

    var body: some View {
        // The glow is expensive, so it sits on the text that doesn't change; only the fill is redrawn.
        Text(text)
            .font(font)
            .foregroundStyle(.white.opacity(0.45))
            .shadow(color: accent.opacity(0.9), radius: 18)
            .overlay {
                KaraokeFill(text: text, font: font, running: spotify.isPlaying && visible) { [spotify] in
                    (spotify.lyricPosition() - start) / max(end - start, 0.2)
                }
            }
    }
}

struct PlainLyricsView: View {
    let lines: [String]
    @AppStorage(Prefs.lyricSize) private var lyricSize = 30.0

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                Text("Unsynced lyrics")
                    .font(.system(size: 11, weight: .semibold))
                    .textCase(.uppercase)
                    .foregroundStyle(.white.opacity(0.4))
                    .padding(.bottom, 8)
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line.isEmpty ? " " : line)
                        .font(.system(size: lyricSize * 0.8, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.85))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.vertical, 60)
            .padding(.trailing, 24)
        }
    }
}

struct Message: View {
    let symbol: String
    let text: String
    var pulsing = false
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 38, weight: .light))
            Text(text)
                .font(.system(size: 18, weight: .semibold, design: .rounded))
        }
        .foregroundStyle(.white.opacity(pulse ? 0.35 : 0.7))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            guard pulsing else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever()) { pulse = true }
        }
    }
}

// MARK: - Not running / permission / idle

struct StatusView: View {
    @EnvironmentObject private var spotify: SpotifyController

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: icon)
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(.white.opacity(0.8))
            Text(title)
                .font(.system(size: 26, weight: .bold, design: .rounded))
            Text(subtitle)
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.6))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            if let button {
                Button(button.label, action: button.action)
                    .buttonStyle(PillStyle())
                    .padding(.top, 6)
            }
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var icon: String {
        switch spotify.status {
        case .connecting: return "dot.radiowaves.left.and.right"
        case .notRunning: return "music.note.house"
        case .permissionDenied: return "lock.shield"
        case .ready: return "play.circle"
        }
    }

    private var title: String {
        switch spotify.status {
        case .connecting: return "Connecting to Spotify…"
        case .notRunning: return "Spotify isn't open"
        case .permissionDenied: return "Allow access to Spotify"
        case .ready: return "Nothing playing"
        }
    }

    private var subtitle: String {
        switch spotify.status {
        case .connecting: return "Hang tight."
        case .notRunning: return "Open the Spotify app and start a song. Verse will pick it up automatically."
        case .permissionDenied: return "Verse needs Automation permission to read what Spotify is playing. Turn on Spotify for Verse in System Settings → Privacy & Security → Automation."
        case .ready: return "Play something in Spotify and the lyrics will show up here."
        }
    }

    private var button: (label: String, action: () -> Void)? {
        switch spotify.status {
        case .notRunning: return ("Open Spotify", spotify.openSpotify)
        case .permissionDenied: return ("Open System Settings", spotify.openAutomationSettings)
        default: return nil
        }
    }
}

struct PillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold, design: .rounded))
            .foregroundStyle(.black)
            .padding(.horizontal, 22)
            .padding(.vertical, 10)
            .background(Capsule().fill(.white))
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(response: 0.25), value: configuration.isPressed)
    }
}
