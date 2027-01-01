import AppKit
import Foundation

struct Track: Equatable {
    let id: String
    let title: String
    let artist: String
    let album: String
    let duration: Double      // seconds
    let artworkURL: URL?
}

/// Talks to the Spotify desktop app through AppleScript.
/// No Spotify developer account or login needed: it reads whatever Spotify is playing.
@MainActor
final class SpotifyController: ObservableObject {
    enum Status: Equatable { case connecting, notRunning, permissionDenied, ready }

    @Published private(set) var status: Status = .connecting
    @Published private(set) var track: Track?
    @Published private(set) var isPlaying = false
    /// Goes up when playback jumps (seek, pause, resync) so paused views redraw.
    @Published private(set) var jumps = 0

    private var anchorPosition: Double = 0
    private var anchorDate = Date()
    private var timer: Timer?
    private var polling = false
    private var pollAgain = false

    private static let sep = "|~|"
    nonisolated private static let bundleID = "com.spotify.client"

    private static let stateScript = """
    if application "Spotify" is running then
        tell application "Spotify"
            set t to current track
            set pos to ((player position) * 1000) as integer
            return (id of t) & "\(sep)" & (name of t) & "\(sep)" & (artist of t) & "\(sep)" & (album of t) & "\(sep)" & ((duration of t) as string) & "\(sep)" & (pos as string) & "\(sep)" & (artwork url of t) & "\(sep)" & ((player state) as string)
        end tell
    else
        return "NOT_RUNNING"
    end if
    """

    // MARK: Lifecycle

    func start() {
        guard timer == nil else { return }
        poll()
        // Spotify announces play, pause and track changes, so polling only has to catch seeks.
        DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.spotify.client.PlaybackStateChanged"), object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                guard app?.bundleIdentifier == Self.bundleID else { return }
                Task { @MainActor in self?.poll() }
            }
        }
        scheduleNextPoll()
    }

    private func scheduleNextPoll() {
        let saving = BatterySaver.shared.active
        let interval: Double = status == .connecting || status == .permissionDenied ? 2
            : isPlaying ? (saving ? 6 : 3) : (saving ? 20 : 10)
        timer?.invalidate()
        let t = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.poll()
                self?.scheduleNextPoll()
            }
        }
        t.tolerance = interval * 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Smoothly interpolated playback position (seconds).
    func position(at date: Date = Date()) -> Double {
        guard isPlaying else { return anchorPosition }
        let p = anchorPosition + date.timeIntervalSince(anchorDate)
        return min(p, track?.duration ?? p)
    }

    /// Position used for lyrics: a small lead so lines light up as they're sung, plus the user's timing offset.
    func lyricPosition(at date: Date = Date()) -> Double {
        position(at: date) + 0.3 + UserDefaults.standard.double(forKey: Prefs.lyricOffset)
    }

    // MARK: Controls

    func playPause() {
        let now = position()
        isPlaying.toggle()
        anchorPosition = now
        anchorDate = Date()
        jumps += 1
        send("playpause")
    }

    func next() { send("next track") }
    func previous() { send("previous track") }

    func seek(to seconds: Double) {
        let s = max(0, seconds)
        anchorPosition = s
        anchorDate = Date()
        jumps += 1
        send("set player position to \(s)")
    }

    func openSpotify() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") else {
            NSWorkspace.shared.open(URL(string: "https://www.spotify.com/download/mac/")!)
            return
        }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    func openAutomationSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!)
    }

    // MARK: Internals

    private func send(_ command: String) {
        Task {
            _ = await Self.run("tell application \"Spotify\" to \(command)")
            try? await Task.sleep(nanoseconds: 150_000_000)
            poll()
        }
    }

    private func poll() {
        guard !polling else { pollAgain = true; return }
        // No need to launch the script helper when Spotify isn't even open.
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).isEmpty else {
            return apply(ScriptResult(output: "NOT_RUNNING", error: nil), requestedAt: Date())
        }
        polling = true
        let requested = Date()
        Task {
            let result = await Self.run(Self.stateScript)
            apply(result, requestedAt: requested)
            polling = false
            if pollAgain { pollAgain = false; poll() }
        }
    }

    private func apply(_ result: ScriptResult, requestedAt: Date) {
        let wasPlaying = isPlaying
        defer { if isPlaying != wasPlaying { scheduleNextPoll() } }

        if let error = result.error {
            if error.contains("-1743") || error.lowercased().contains("not authorized") {
                setStatus(.permissionDenied)
            } else {
                // Usually "no current track" (Spotify open but idle).
                setStatus(.ready)
                clearTrack()
            }
            return
        }

        let out = result.output
        if out == "NOT_RUNNING" {
            setStatus(.notRunning)
            clearTrack()
            return
        }

        let parts = out.components(separatedBy: Self.sep)
        guard parts.count >= 8 else { return }

        let newTrack = Track(
            id: parts[0],
            title: parts[1],
            artist: parts[2],
            album: parts[3],
            duration: (Double(parts[4]) ?? 0) / 1000,
            artworkURL: URL(string: parts[6])
        )
        let reported = (Double(parts[5]) ?? 0) / 1000
        let playing = parts[7] == "playing"

        let sameTrack = newTrack.id == track?.id
        let drift = abs(position(at: requestedAt) - reported)
        if !sameTrack || playing != isPlaying || drift > 0.4 {
            anchorPosition = reported
            anchorDate = requestedAt
            jumps += 1
        }

        setStatus(.ready)
        if !sameTrack { track = newTrack }
        if isPlaying != playing { isPlaying = playing }
    }

    // Only publish real changes: every publish redraws the windows.
    private func setStatus(_ new: Status) { if status != new { status = new } }
    private func clearTrack() {
        if track != nil { track = nil }
        if isPlaying { isPlaying = false }
    }

    // MARK: AppleScript runner (osascript keeps it off the main thread)

    struct ScriptResult { let output: String; let error: String? }

    nonisolated static func run(_ source: String) async -> ScriptResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
                process.arguments = ["-e", source]
                let out = Pipe(), err = Pipe()
                process.standardOutput = out
                process.standardError = err
                do {
                    try process.run()
                } catch {
                    continuation.resume(returning: ScriptResult(output: "", error: error.localizedDescription))
                    return
                }
                let outData = out.fileHandleForReading.readDataToEndOfFile()
                let errData = err.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()

                let output = String(data: outData, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let errorText = String(data: errData, encoding: .utf8)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let failed = process.terminationStatus != 0
                continuation.resume(returning: ScriptResult(
                    output: output,
                    error: failed ? (errorText.isEmpty ? "error" : errorText) : nil
                ))
            }
        }
    }
}
