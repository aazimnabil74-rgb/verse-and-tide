import AppKit
import IOKit.ps
import SwiftUI

/// Decides when Verse should go easy on the battery.
@MainActor
final class BatterySaver: ObservableObject {
    enum Mode: String, CaseIterable, Identifiable {
        case auto, always, off
        var id: String { rawValue }
        var title: String {
            switch self {
            case .auto: "On battery"
            case .always: "Always"
            case .off: "Never"
            }
        }
    }

    static let shared = BatterySaver()

    /// True while saving: still background, no karaoke sweep or blur, fewer updates.
    @Published private(set) var active = false

    private init() {
        refresh()
        let center = NotificationCenter.default
        for name in [UserDefaults.didChangeNotification, .NSProcessInfoPowerStateDidChange] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
        }
        // macOS calls this when the charger is plugged in or out.
        let changed: IOPowerSourceCallbackType = { _ in
            Task { @MainActor in BatterySaver.shared.refresh() }
        }
        if let source = IOPSNotificationCreateRunLoopSource(changed, nil)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }
    }

    private func refresh() {
        let mode = Mode(rawValue: UserDefaults.standard.string(forKey: Prefs.batterySaver) ?? "") ?? .auto
        let new = switch mode {
        case .always: true
        case .off: false
        case .auto: Self.onBattery || ProcessInfo.processInfo.isLowPowerModeEnabled
        }
        if new != active { active = new }
    }

    private static var onBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return type as String == kIOPSBatteryPowerValue
    }
}

// MARK: - Only draw what can be seen

/// Ticks at `interval` while `running`. Otherwise draws once and rests.
struct LiveSchedule: TimelineSchedule {
    let interval: Double
    let running: Bool

    func entries(from start: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        var next: Date? = start
        return AnyIterator {
            guard let current = next else { return nil }
            next = running ? current.addingTimeInterval(interval) : nil
            return current
        }
    }
}

private struct WindowVisibleKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// False while the window is minimised, on another Space, or completely covered.
    var windowVisible: Bool {
        get { self[WindowVisibleKey.self] }
        set { self[WindowVisibleKey.self] = newValue }
    }
}

extension View {
    func tracksWindowVisibility() -> some View { modifier(WindowVisibility()) }
}

private struct WindowVisibility: ViewModifier {
    @State private var visible = true
    func body(content: Content) -> some View {
        content
            .environment(\.windowVisible, visible)
            .background(OcclusionReader { if visible != $0 { visible = $0 } })
    }
}

private struct OcclusionReader: NSViewRepresentable {
    let onChange: (Bool) -> Void

    func makeNSView(context: Context) -> ReaderView { ReaderView() }
    func updateNSView(_ view: ReaderView, context: Context) { view.onChange = onChange }

    final class ReaderView: NSView {
        var onChange: ((Bool) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(report),
                                                   name: NSWindow.didChangeOcclusionStateNotification, object: window)
        }

        @objc private func report() {
            guard let window else { return }
            onChange?(window.occlusionState.contains(.visible))
        }
    }
}

// MARK: - Motion without redrawing SwiftUI

/// A layer-backed view that steps at a fixed low rate, and not at all when stopped.
/// Each step changes one layer, so neither SwiftUI nor the rest of the window is redrawn by Verse.
class SteppingView: NSView {
    private var timer: Timer?

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func step() {}

    func run(_ running: Bool, perSecond rate: Double) {
        guard running != (timer != nil) else { return }
        timer?.invalidate()
        timer = nil
        guard running else { return }
        let t = Timer(timeInterval: 1 / rate, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            MainActor.assumeIsolated { self.step() }
        }
        t.tolerance = 0.2 / rate
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { run(false, perSecond: 1) }
    }

    func withoutAnimation(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        CATransaction.commit()
    }
}

/// Two slowly turning copies of the blurred cover. The blur hides the low frame rate.
struct MovingBackdrop: NSViewRepresentable {
    let image: NSImage?
    let moving: Bool

    func makeNSView(context: Context) -> BackdropView { BackdropView() }
    func updateNSView(_ view: BackdropView, context: Context) {
        view.show(image)
        view.run(moving, perSecond: BackdropView.rate)
    }

    final class BackdropView: SteppingView {
        static let rate = 12.0
        private let back = CALayer(), front = CALayer()
        private var image: NSImage?
        private var seconds = 0.0

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            layer?.masksToBounds = true
            front.opacity = 0.5
            layer?.addSublayer(back)
            layer?.addSublayer(front)
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func layout() {
            super.layout()
            let w = bounds.width, h = bounds.height
            // Big enough that no edge shows at any angle.
            let side = 2 * hypot(w * 0.8, h * 0.75)
            withoutAnimation {
                for layer in [back, front] { layer.bounds = CGRect(x: 0, y: 0, width: side, height: side) }
                back.position = CGPoint(x: w * 0.25, y: h * 0.3)
                front.position = CGPoint(x: w * 0.8, y: h * 0.75)
            }
        }

        override func step() {
            seconds += 1 / Self.rate
            withoutAnimation {
                back.setAffineTransform(CGAffineTransform(rotationAngle: seconds * 4 * .pi / 180))
                front.setAffineTransform(CGAffineTransform(rotationAngle: -seconds * 3 * .pi / 180))
            }
        }

        func show(_ new: NSImage?) {
            guard new !== image else { return }
            image = new
            let contents = new?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            for layer in [back, front] {
                let fade = CATransition()
                fade.type = .fade
                fade.duration = 1
                layer.add(fade, forKey: "fade")
                layer.contents = contents
            }
        }
    }
}

/// White copy of the active lyric, revealed left to right as it's sung.
struct KaraokeFill: NSViewRepresentable {
    let text: String
    let font: Font
    let running: Bool
    /// 0...1, how much of the line has been sung right now.
    let progress: @MainActor () -> Double

    func makeNSView(context: Context) -> FillView { FillView() }
    func updateNSView(_ view: FillView, context: Context) {
        view.progress = progress
        view.label.rootView = Self.label(text, font)
        view.step()
        view.run(running && progress() < 1, perSecond: 20)
    }

    static func label(_ text: String, _ font: Font) -> AnyView {
        AnyView(Text(text).font(font).foregroundStyle(.white)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading))
    }

    final class FillView: SteppingView {
        let label = NSHostingView(rootView: AnyView(EmptyView()))
        var progress: (@MainActor () -> Double)?
        private let fill = CAGradientLayer()

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            label.sizingOptions = []
            addSubview(label)
            fill.startPoint = CGPoint(x: 0, y: 0.5)
            fill.endPoint = CGPoint(x: 1, y: 0.5)
            layer?.mask = fill
        }

        required init?(coder: NSCoder) { fatalError("not used") }

        override func layout() {
            super.layout()
            // A hair wider than the text below, so rounding can't wrap it differently.
            label.frame = CGRect(x: 0, y: 0, width: bounds.width + 1, height: bounds.height)
            withoutAnimation { fill.frame = bounds }
        }

        override func step() {
            let p = min(max(progress?() ?? 0, 0), 1)
            let clear = NSColor.clear.cgColor, solid = NSColor.black.cgColor
            withoutAnimation {
                fill.colors = p >= 1 ? [solid, solid, solid] : [solid, solid, clear]
                fill.locations = [0, NSNumber(value: p), NSNumber(value: min(p + 0.08, 1))]
            }
            if p >= 1 { run(false, perSecond: 1) }
        }
    }
}
