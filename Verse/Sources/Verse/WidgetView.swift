import SwiftUI
import AppKit

enum WidgetSize: String, CaseIterable, Identifiable {
    case small, medium, large
    var id: String { rawValue }
    var title: String { rawValue.capitalized }
    var dimensions: CGSize {
        switch self {
        case .small: return CGSize(width: 176, height: 176)
        case .medium: return CGSize(width: 400, height: 156)
        case .large: return CGSize(width: 400, height: 340)
        }
    }
}

/// The desktop widget window: a card that sits on the desktop behind your windows, or floats on top.
struct WidgetView: View {
    @Environment(\.dismissWindow) private var dismissWindow
    @AppStorage(Prefs.widgetOnDesktop) private var onDesktop = true
    @AppStorage(Prefs.widgetSize) private var size: WidgetSize = .medium
    @AppStorage(Prefs.widgetOpen) private var widgetOpen = false

    var body: some View {
        NowPlayingCard(size: size)
            .background(WidgetWindowConfigurator(onDesktop: onDesktop))
            .tracksWindowVisibility()
            .ignoresSafeArea()
            .onAppear { widgetOpen = true }
            .contextMenu {
                Picker("Size", selection: $size) {
                    ForEach(WidgetSize.allCases) { Text($0.title).tag($0) }
                }
                Toggle("Stay on Desktop (behind windows)", isOn: $onDesktop)
                Divider()
                Button("Close Widget") {
                    widgetOpen = false
                    dismissWindow(id: "widget")
                }
            }
    }
}

/// Now-playing card used by the widget (all sizes) and the menu bar panel.
struct NowPlayingCard: View {
    let size: WidgetSize
    @EnvironmentObject private var spotify: SpotifyController
    @EnvironmentObject private var nowPlaying: NowPlayingModel

    var body: some View {
        let dims = size.dimensions
        content
            .frame(width: dims.width, height: dims.height)
            .background {
                ZStack {
                    Color.black
                    if let backdrop = nowPlaying.backdrop {
                        Image(nsImage: backdrop)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: max(dims.width, dims.height) * 1.4,
                                   height: max(dims.width, dims.height) * 1.4)
                            .transition(.opacity)
                    }
                    LinearGradient(colors: [.black.opacity(0.15), .black.opacity(0.5)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
                .frame(width: dims.width, height: dims.height)
                .clipped()
            }
            .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(.white.opacity(0.15), lineWidth: 0.5))
            .foregroundStyle(.white)
            .environment(\.colorScheme, .dark)
            .animation(.easeInOut(duration: 0.6), value: nowPlaying.trackID)
            .animation(.spring(response: 0.5, dampingFraction: 0.85), value: size)
    }

    @ViewBuilder private var content: some View {
        switch size {
        case .small: small
        case .medium: medium
        case .large: large
        }
    }

    // Small: full-bleed cover, title + live lyric, play button.
    private var small: some View {
        ZStack(alignment: .bottomLeading) {
            artworkImage
                .frame(width: 176, height: 176)
                .clipped()
            LinearGradient(stops: [.init(color: .clear, location: 0.3),
                                   .init(color: .black.opacity(0.75), location: 0.65),
                                   .init(color: .black.opacity(0.92), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 2) {
                Text(spotify.track?.title ?? "Nothing playing")
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .lineLimit(1)
                CurrentLyricLine(fontSize: 11, lines: 2)
            }
            .padding(12)
        }
        .overlay(alignment: .topTrailing) {
            Button { spotify.playPause() } label: {
                Image(systemName: spotify.isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 12, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 30, height: 30)
                    .background(.ultraThinMaterial, in: Circle())
            }
            .buttonStyle(PressStyle())
            .padding(10)
        }
    }

    // Medium: cover + title, artist, live lyric, progress, controls.
    private var medium: some View {
        HStack(spacing: 16) {
            artwork(124)
            VStack(alignment: .leading, spacing: 3) {
                titles
                if spotify.track != nil {
                    CurrentLyricLine(fontSize: 13, lines: 2)
                        .padding(.top, 6)
                }
                Spacer(minLength: 0)
                progressAndControls
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(16)
    }

    // Large: header row + a three-line rolling lyric view.
    private var large: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                artwork(100)
                VStack(alignment: .leading, spacing: 3) {
                    titles
                    Spacer(minLength: 0)
                    progressAndControls
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(height: 100)
            RollingLyrics()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(18)
    }

    @ViewBuilder private var titles: some View {
        if let track = spotify.track {
            Text(track.title)
                .font(.system(size: 16, weight: .bold, design: .rounded))
                .lineLimit(1)
            Text(track.artist)
                .font(.system(size: 12, weight: .medium))
                .opacity(0.65)
                .lineLimit(1)
        } else {
            Text(spotify.status == .notRunning ? "Spotify isn't open" : "Nothing playing")
                .font(.system(size: 16, weight: .bold, design: .rounded))
            Text("Play a song in Spotify")
                .font(.system(size: 12)).opacity(0.6)
        }
    }

    private var progressAndControls: some View {
        VStack(spacing: 6) {
            if let track = spotify.track {
                MiniProgress(duration: track.duration, tint: nowPlaying.accent)
            }
            HStack(spacing: 22) {
                MiniButton(symbol: "backward.fill", size: 13) { spotify.previous() }
                MiniButton(symbol: spotify.isPlaying ? "pause.fill" : "play.fill", size: 18) { spotify.playPause() }
                MiniButton(symbol: "forward.fill", size: 13) { spotify.next() }
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder private var artworkImage: some View {
        if let image = nowPlaying.artwork {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
            ZStack {
                Color.white.opacity(0.1)
                Image(systemName: "music.note").font(.system(size: 36, weight: .light)).opacity(0.4)
            }
        }
    }

    private func artwork(_ side: CGFloat) -> some View {
        artworkImage
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: side * 0.13, style: .continuous))
            .shadow(color: .black.opacity(0.4), radius: 12, y: 6)
            .scaleEffect(spotify.isPlaying ? 1 : 0.93)
            .animation(.spring(response: 0.45, dampingFraction: 0.7), value: spotify.isPlaying)
    }
}

/// The lyric line being sung right now, sliding up as it changes.
struct CurrentLyricLine: View {
    var fontSize: CGFloat = 13
    var lines: Int = 2
    @ObservedObject private var saver = BatterySaver.shared
    @EnvironmentObject private var nowPlaying: NowPlayingModel

    var body: some View {
        let (key, text) = current
        ZStack(alignment: .topLeading) {
            Text(text)
                .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                .foregroundStyle(nowPlaying.accent)
                .lineLimit(lines)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .id(key)
                .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                        removal: .move(edge: .top).combined(with: .opacity)))
        }
        .animation(saver.active ? nil : .spring(response: 0.45, dampingFraction: 0.85), value: key)
        .frame(height: fontSize * 1.35 * CGFloat(lines), alignment: .topLeading)
        .clipped()
    }

    private var current: (String, String) {
        switch nowPlaying.lyrics {
        case .loaded(.synced(let lines)):
            guard let i = nowPlaying.activeIndex, lines.indices.contains(i) else { return ("intro", "♪") }
            let text = lines[i].text.isEmpty ? "♪" : lines[i].text
            return ("\(nowPlaying.trackID ?? "")-\(i)", text)
        case .loaded(.instrumental): return ("inst", "♪ Instrumental")
        case .loaded(.plain): return ("plain", "Lyrics aren't synced for this song")
        case .loaded(.notFound): return ("none", "No lyrics found")
        case .loading: return ("loading", "…")
        case .idle: return ("idle", "")
        }
    }
}

/// Current line plus the next two, rolling upward (large widget).
struct RollingLyrics: View {
    @ObservedObject private var saver = BatterySaver.shared
    @EnvironmentObject private var nowPlaying: NowPlayingModel

    var body: some View {
        switch nowPlaying.lyrics {
        case .loaded(.synced(let lines)):
            let active = nowPlaying.activeIndex.flatMap { lines.indices.contains($0) ? $0 : nil }
            let start = max((active ?? 0) - 1, 0)
            let visible = Array(lines[start..<min(start + 5, lines.count)])
            VStack(alignment: .leading, spacing: 8) {
                ForEach(visible) { line in
                    let isActive = line.id == active
                    let isPast = active.map { line.id < $0 } ?? false
                    Text(line.text.isEmpty ? "♪" : line.text)
                        .font(.system(size: isActive ? 20 : 16, weight: .bold, design: .rounded))
                        .foregroundStyle(isActive ? Color.white : Color.white.opacity(isPast ? 0.25 : 0.4))
                        .shadow(color: isActive ? nowPlaying.accent.opacity(0.6) : .clear, radius: 10)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity),
                                                removal: .move(edge: .top).combined(with: .opacity)))
                }
            }
            .animation(saver.active ? nil : .spring(response: 0.5, dampingFraction: 0.85), value: active)
        default:
            CurrentLyricLine(fontSize: 16, lines: 3)
        }
    }
}

struct MiniProgress: View {
    let duration: Double
    let tint: Color
    @EnvironmentObject private var spotify: SpotifyController
    @Environment(\.windowVisible) private var visible

    var body: some View {
        TimelineView(LiveSchedule(interval: 1, running: spotify.isPlaying && visible)) { _ in
            let f = duration > 0 ? min(max(spotify.position() / duration, 0), 1) : 0
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.2))
                    Capsule().fill(tint).frame(width: geo.size.width * f)
                }
            }
            .frame(height: 4)
        }
    }
}

struct MiniButton: View {
    let symbol: String
    let size: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .semibold))
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 30, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }
}

/// Turns the SwiftUI window into a borderless, transparent, draggable widget.
struct WidgetWindowConfigurator: NSViewRepresentable {
    let onDesktop: Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { configure(view.window, first: true) }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { configure(view.window, first: false) }
    }

    private func configure(_ window: NSWindow?, first: Bool) {
        guard let window else { return }
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.styleMask.insert(.fullSizeContentView)
        for button in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            window.standardWindowButton(button)?.isHidden = true
        }
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovableByWindowBackground = true
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
        window.level = onDesktop
            ? NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
            : .floating
        if first { window.setFrameAutosaveName("VerseWidget") }
    }
}

/// Opens the widget from a button or menu.
struct ShowWidgetButton: View {
    @Environment(\.openWindow) private var openWindow
    var compact = false

    var body: some View {
        if compact {
            Button { openWindow(id: "widget") } label: {
                CircleIcon(symbol: "rectangle.on.rectangle")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.white.opacity(0.6))
            .help("Show desktop widget")
        } else {
            Button("Show Desktop Widget") { openWindow(id: "widget") }
                .keyboardShortcut("w", modifiers: [.command, .shift])
        }
    }
}
