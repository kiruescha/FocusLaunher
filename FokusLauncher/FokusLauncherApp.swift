import SwiftUI

/// Der Fokus-Launcher läuft unsichtbar im Hintergrund (kein Dock-Symbol, kein Menüleisten-Symbol).
/// Bedient wird alles über die Kamera-Notch; die Einstellungen öffnen sich über das Zahnrad dort.
@main
struct FokusLauncherApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Einstellungen …") { AppState.shared.showSettings() }
                    .keyboardShortcut(",")
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        // Nur eine Kopie darf laufen (z.B. Xcode-Build + Kopie im Programme-Ordner),
        // sonst blockieren sich die Tastenkürzel gegenseitig.
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0 != NSRunningApplication.current }
        for other in others {
            Log.write("Andere laufende Kopie beendet: \(other.bundleURL?.path ?? "?")")
            if !other.terminate() { other.forceTerminate() }
        }
        Notifier.requestPermission()
        let delay: TimeInterval = others.isEmpty ? 0 : 0.8
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            MainActor.assumeIsolated { AppState.shared.start() }
        }
    }

    /// Wird die App ein zweites Mal geöffnet (z.B. per Doppelklick im Programme-Ordner),
    /// gehen die Einstellungen auf – sonst würde man gar nichts sehen.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        AppState.shared.showSettings()
        return true
    }
}
