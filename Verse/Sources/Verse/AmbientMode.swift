import SwiftUI
import AppKit

/// Full-screen "Now Playing" screen, like a screensaver.
/// Comes up when the Mac has been idle for a while and Spotify is playing,
/// or on demand (⇧⌘F). Any mouse movement, click or key press dismisses it.
@MainActor
final class AmbientController: ObservableObject {
    @Published private(set) var isShowing = false

    private var window: NSWindow?
    private var timer: Timer?
    private var lastIdle: Double = 0
    private var shownAt = Date.distantPast
    private weak var spotify: SpotifyController?
    private weak var nowPlaying: NowPlayingModel?

    func start(spotify: SpotifyController, nowPlaying: NowPlayingModel) {
        guard timer == nil else { return }
        self.spotify = spotify
        self.nowPlaying = nowPlaying
        scheduleTick()
    }

    /// Checks often while showing (to get out of the way fast), rarely otherwise.
    private func scheduleTick() {
        timer?.invalidate()
        let interval = isShowing ? 0.25 : 2
        let t = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
                self?.scheduleTick()
            }
        }
        t.tolerance = interval * 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Seconds since the last keyboard/mouse/trackpad input anywhere on the Mac. Needs no permissions.
    static func idleSeconds() -> Double {
        CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
    }

    private func tick() {
        let idle = Self.idleSeconds()
        defer { lastIdle = idle }

        if isShowing {
            // Idle time resetting means the user touched something: get out of the way.
            if Date().timeIntervalSince(shownAt) > 1.2 && idle < lastIdle { hide() }
            return
        }

        let defaults = UserDefaults.standard
        let enabled = defaults.object(forKey: Prefs.ambientEnabled) as? Bool ?? true
        let delay = defaults.object(forKey: Prefs.ambientDelay) as? Double ?? 60
        if enabled, spotify?.isPlaying == true, idle >= delay, lastIdle < delay {
            show()
        }
    }

    func toggle() { isShowing ? hide() : show() }

    func show() {
        guard !isShowing, let spotify, let nowPlaying,
              let screen = NSScreen.main ?? NSScreen.screens.first else { return }

        let w = NSWindow(contentRect: screen.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        w.level = .screenSaver
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        w.backgroundColor = .black
        w.isOpaque = true
        w.isReleasedWhenClosed = false
        w.contentView = NSHostingView(rootView: AnyView(
            AmbientView()
                .environmentObject(spotify)
                .environmentObject(nowPlaying)
        ))
        w.setFrame(screen.frame, display: true)
        w.alphaValue = 0
        w.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.9
            w.animator().alphaValue = 1
        }
        NSCursor.setHiddenUntilMouseMoves(true)

        window = w
        shownAt = Date()
        isShowing = true
        lastIdle = Self.idleSeconds()
        scheduleTick()
    }

    func hide() {
        guard let w = window else { return }
        window = nil
        isShowing = false
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.35
            w.animator().alphaValue = 0
        }, completionHandler: {
            DispatchQueue.main.async { w.orderOut(nil) }
        })
    }
}

struct AmbientView: View {
    @EnvironmentObject private var spotify: SpotifyController
    @EnvironmentObject private var nowPlaying: NowPlayingModel
    @State private var showHint = true

    var body: some View {
        GeometryReader { geo in
            let art = min(geo.size.height * 0.46, geo.size.width * 0.3)
            ZStack {
                AmbientBackdrop(image: nowPlaying.backdrop)

                HStack(alignment: .center, spacing: geo.size.width * 0.06) {
                    VStack(alignment: .leading, spacing: art * 0.08) {
                        artwork(art)
                        if let track = spotify.track {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(track.title)
                                    .font(.system(size: art * 0.085, weight: .bold, design: .rounded))
                                    .lineLimit(2)
                                Text(track.artist)
                                    .font(.system(size: art * 0.055, weight: .medium))
                                    .opacity(0.65)
                                    .lineLimit(1)
                                if track.duration > 0 {
                                    MiniProgress(duration: track.duration, tint: nowPlaying.accent)
                                        .padding(.top, 14)
                                }
                            }
                            .id(track.id)
                            .transition(.opacity)
                        }
                    }
                    .frame(width: art)

                    LyricsPanel(scale: 1.7, showCredit: false)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .padding(.horizontal, geo.size.width * 0.07)
                .padding(.vertical, geo.size.height * 0.08)
                .animation(.easeInOut(duration: 0.8), value: nowPlaying.trackID)
            }
            .overlay(alignment: .topTrailing) {
                ClockView()
                    .padding(.top, geo.size.height * 0.05)
                    .padding(.trailing, geo.size.width * 0.05)
            }
            .overlay(alignment: .bottom) {
                if showHint {
                    Text("Move the mouse or press any key to exit")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(.bottom, 32)
                        .transition(.opacity)
                }
            }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .ignoresSafeArea()
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) {
                withAnimation(.easeOut(duration: 0.8)) { showHint = false }
            }
        }
    }

    private func artwork(_ side: CGFloat) -> some View {
        ZStack {
            Color.white.opacity(0.08)
            if let image = nowPlaying.artwork {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: "music.note")
                    .font(.system(size: side * 0.25, weight: .light))
                    .opacity(0.3)
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: side * 0.06, style: .continuous))
        .shadow(color: nowPlaying.accent.opacity(0.35), radius: 60)
        .shadow(color: .black.opacity(0.5), radius: 40, y: 24)
        .scaleEffect(spotify.isPlaying ? 1 : 0.92)
        .animation(.spring(response: 0.6, dampingFraction: 0.75), value: spotify.isPlaying)
    }
}

struct ClockView: View {
    var body: some View {
        TimelineView(.everyMinute) { ctx in
            VStack(alignment: .trailing, spacing: 2) {
                Text(ctx.date, format: .dateTime.hour().minute())
                    .font(.system(size: 56, weight: .semibold, design: .rounded).monospacedDigit())
                Text(ctx.date, format: .dateTime.weekday(.wide).month(.wide).day())
                    .font(.system(size: 17, weight: .medium, design: .rounded))
                    .opacity(0.65)
            }
        }
        .opacity(0.85)
    }
}
