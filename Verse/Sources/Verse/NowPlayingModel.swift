import AppKit
import Combine
import CoreImage
import SwiftUI

/// Loads artwork, derives colors and fetches lyrics whenever the track changes.
@MainActor
final class NowPlayingModel: ObservableObject {
    enum LyricsState: Equatable {
        case idle, loading
        case loaded(LyricsResult)
    }

    @Published private(set) var artwork: NSImage?
    @Published private(set) var backdrop: NSImage?
    @Published private(set) var accent: Color = .white
    @Published private(set) var lyrics: LyricsState = .idle
    @Published private(set) var trackID: String?
    /// The lyric line being sung right now (drives the menu bar text).
    @Published private(set) var currentLine: String = ""

    /// Index of that line in the synced lyrics.
    @Published private(set) var activeIndex: Int?

    private var cancellable: AnyCancellable?
    private weak var spotify: SpotifyController?
    private var ticker: Timer?

    func bind(to spotify: SpotifyController) {
        guard cancellable == nil else { return }
        self.spotify = spotify
        cancellable = spotify.$track
            .removeDuplicates()
            .sink { [weak self] track in self?.load(track) }
        scheduleTick()
    }

    private func scheduleTick() {
        let interval = spotify?.isPlaying == true ? 0.1 : 0.5
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
                self?.scheduleTick()
            }
        }
        timer.tolerance = interval * 0.3
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func tick() {
        guard let spotify else { return }
        var text = ""
        var index: Int?
        if spotify.track != nil, case .loaded(.synced(let lines)) = lyrics,
           let i = lines.activeIndex(at: spotify.lyricPosition()) {
            text = lines[i].text
            index = i
        }
        if index != activeIndex { activeIndex = index }
        if text != currentLine { currentLine = text }
    }

    private func load(_ track: Track?) {
        guard track?.id != trackID else { return }
        trackID = track?.id
        activeIndex = nil
        guard let track else {
            lyrics = .idle
            return
        }

        lyrics = .loading
        let id = track.id

        Task {
            let result = await LyricsService.shared.lyrics(for: track)
            if self.trackID == id {
                withAnimation(.easeInOut(duration: 0.4)) { self.lyrics = .loaded(result) }
                self.tick()
            }
        }

        if let url = track.artworkURL {
            Task {
                guard let (data, _) = try? await URLSession.shared.data(from: url) else { return }
                let processed = await Task.detached(priority: .userInitiated) { ArtworkProcessor.process(data) }.value
                guard self.trackID == id, let processed else { return }
                withAnimation(.easeInOut(duration: 0.8)) {
                    self.artwork = processed.image
                    self.backdrop = processed.backdrop
                    self.accent = Color(nsColor: processed.accent)
                }
            }
        }
    }
}

enum ArtworkProcessor {
    struct Output { let image: NSImage; let backdrop: NSImage?; let accent: NSColor }

    private static let context = CIContext(options: [.useSoftwareRenderer: false])

    static func process(_ data: Data) -> Output? {
        guard let image = NSImage(data: data), let ci = CIImage(data: data) else { return nil }

        // Small, heavily blurred, extra-saturated copy for the ambient background.
        let scale = 256 / max(ci.extent.width, 1)
        let small = ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let blurred = small
            .clampedToExtent()
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.6])
            .applyingGaussianBlur(sigma: 20)
            .cropped(to: small.extent)
        var backdrop: NSImage?
        if let cg = context.createCGImage(blurred, from: small.extent) {
            backdrop = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }

        // Average color -> bright, saturated accent.
        var accent = NSColor.white
        if let avg = CIFilter(name: "CIAreaAverage", parameters: [
            kCIInputImageKey: ci, kCIInputExtentKey: CIVector(cgRect: ci.extent)
        ])?.outputImage {
            var px = [UInt8](repeating: 0, count: 4)
            context.render(avg, toBitmap: &px, rowBytes: 4,
                           bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
            let base = NSColor(red: CGFloat(px[0]) / 255, green: CGFloat(px[1]) / 255,
                               blue: CGFloat(px[2]) / 255, alpha: 1)
            if let hsb = base.usingColorSpace(.deviceRGB) {
                accent = NSColor(hue: hsb.hueComponent,
                                 saturation: min(hsb.saturationComponent * 1.3, 0.75),
                                 brightness: max(hsb.brightnessComponent, 0.85), alpha: 1)
            }
        }
        return Output(image: image, backdrop: backdrop, accent: accent)
    }
}
