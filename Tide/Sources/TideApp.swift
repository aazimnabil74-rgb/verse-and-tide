import ServiceManagement
import SwiftUI

@main
struct TideApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra("Tide", systemImage: "water.waves") { PanelView() }
            .menuBarExtraStyle(.window)
    }
}

/// Tide lives in the menu bar. The window shows on first launch and whenever the app is opened again.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private var observer: NSObjectProtocol?
    private var last: WaveEngine.Options?
    static let engine = KeyboardBacklight().map(WaveEngine.init)

    func applicationDidFinishLaunching(_ notification: Notification) {
        applySettings()
        observer = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.applySettings() } }

        if !UserDefaults.standard.bool(forKey: "welcomed") {
            UserDefaults.standard.set(true, forKey: "welcomed")
            showWindow()
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow()
        return false
    }

    func applicationWillTerminate(_ notification: Notification) { Self.engine?.stopAndWait() }

    private func applySettings() {
        let d = UserDefaults.standard
        let new = WaveEngine.Options(
            on: d.object(forKey: "on") as? Bool ?? true,
            brightness: Float(d.object(forKey: "brightness") as? Double ?? 1),
            pace: d.object(forKey: "pace") as? Double ?? 1)
        guard new != last else { return }
        last = new
        Self.engine?.apply(new)
    }

    private func showWindow() {
        if window == nil {
            let w = NSWindow(contentViewController: NSHostingController(rootView: PanelView()))
            w.title = "Tide"
            w.styleMask = [.titled, .closable]
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

struct PanelView: View {
    @AppStorage("on") private var on = true
    @AppStorage("brightness") private var brightness = 1.0
    @AppStorage("pace") private var pace = 1.0
    @State private var atLogin = false
    @State private var loginError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if AppDelegate.engine == nil {
                Text("This Mac has no keyboard light that Tide can control.")
            } else {
                Toggle(isOn: $on) {
                    Text("Waves when I type").font(.headline)
                }
                .toggleStyle(.switch)
                Group {
                    Picker("Water", selection: $pace) {
                        Text("Calm").tag(0.6)
                        Text("Normal").tag(1.0)
                        Text("Lively").tag(1.7)
                    }
                    .pickerStyle(.segmented)
                    HStack {
                        Text("Brightness")
                        Slider(value: $brightness, in: 0.2...1)
                    }
                }
                .disabled(!on)
            }
            Divider()
            Toggle("Open at login", isOn: $atLogin)
                .onChange(of: atLogin) { _, new in setLogin(new) }
            if let loginError { Text(loginError).font(.caption).foregroundStyle(.red) }
            Text("Tide sees how many keys you press, never which ones. It lives in the menu bar.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Quit Tide") { NSApp.terminate(nil) }
        }
        .padding(18)
        .frame(width: 300)
        .onAppear { atLogin = SMAppService.mainApp.status == .enabled }
    }

    private func setLogin(_ new: Bool) {
        guard new != (SMAppService.mainApp.status == .enabled) else { return }
        do {
            if new { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch {
            loginError = "Couldn't change this: \(error.localizedDescription)"
            atLogin = SMAppService.mainApp.status == .enabled
        }
    }
}
