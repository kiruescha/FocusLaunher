import AppKit
import SwiftUI

/// Öffnet Inbox- und Einstellungsfenster. (Für eine reine Menüleisten-App zuverlässiger als SwiftUI-Fenster.)
@MainActor
final class WindowManager {
    static let shared = WindowManager()
    private var windows: [String: NSWindow] = [:]

    private init() {}

    func show<Content: View>(id: String, title: String, size: NSSize, floating: Bool = false,
                             @ViewBuilder content: () -> Content) {
        let window: NSWindow
        if let existing = windows[id] {
            window = existing
        } else {
            window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
            window.title = title
            window.isReleasedWhenClosed = false
            // Dunkles Gehäuse wie die Insel
            window.appearance = NSAppearance(named: .darkAqua)
            window.backgroundColor = Theme.nsBody
            window.titlebarAppearsTransparent = true
            window.contentViewController = NSHostingController(rootView: content())
            window.setContentSize(size)
            window.center()
            window.setFrameAutosaveName("FokusLauncher.\(id)")
            // Auf dem aktuellen Schreibtisch öffnen – auch wenn gerade eine App im Vollbild ist
            window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
            windows[id] = window
        }
        window.level = floating ? .floating : .normal
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func setFloating(id: String, _ floating: Bool) {
        windows[id]?.level = floating ? .floating : .normal
    }

    func isVisible(id: String) -> Bool {
        windows[id]?.isVisible ?? false
    }

    func close(id: String) {
        windows[id]?.close()
    }
}
