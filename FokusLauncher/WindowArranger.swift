import AppKit
import ApplicationServices

/// Bringt Fenster anderer Apps in den gewünschten Zustand (Vollbild / maximiert).
/// Nutzt die Bedienungshilfen-API (Accessibility). Dafür muss der Fokus-Launcher unter
/// Systemeinstellungen › Datenschutz & Sicherheit › Bedienungshilfen erlaubt sein.
@MainActor
enum WindowArranger {

    struct Target {
        let name: String
        let app: NSRunningApplication
        let mode: WindowMode
    }

    /// Hat der Fokus-Launcher die Bedienungshilfen-Berechtigung?
    static var isTrusted: Bool { AXIsProcessTrusted() }

    /// Zeigt (einmalig pro macOS-Entscheidung) die System-Abfrage für die Bedienungshilfen.
    static func promptForTrust() {
        // "AXTrustedCheckOptionPrompt" == kAXTrustedCheckOptionPrompt
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Ordnet die Fenster an: erst alle maximierten Apps, dann nacheinander die Vollbild-Apps
    /// (mit Pause, damit sich die Space-Animationen nicht überschneiden).
    /// Gibt Probleme zurück (leer = alles geklappt).
    static func arrange(_ targets: [Target]) async -> [String] {
        var problems: [String] = []
        let relevant = targets.filter { $0.mode == .maximized || $0.mode == .fullscreen }
        guard !relevant.isEmpty else { return [] }

        guard isTrusted else {
            Log.write("Fenster: Bedienungshilfen NICHT erlaubt – Vollbild/Maximieren übersprungen")
            return ["Für Vollbild/Maximieren bitte Bedienungshilfen erlauben"]
        }

        for target in relevant where target.mode == .maximized {
            let ok = await maximize(target)
            if !ok { problems.append("\(target.name) konnte nicht maximiert werden") }
        }

        var isFirst = true
        for target in relevant where target.mode == .fullscreen {
            if !isFirst { try? await Task.sleep(nanoseconds: 1_200_000_000) }
            isFirst = false
            let ok = await fullscreen(target)
            if !ok { problems.append("\(target.name) konnte nicht ins Vollbild") }
        }
        return problems
    }

    // MARK: Einzelne Modi

    private static func maximize(_ target: Target) async -> Bool {
        guard let window = await waitForWindow(of: target.app) else {
            Log.write("Fenster: \(target.name) – kein Fenster gefunden (Maximieren)")
            return false
        }
        if isFullScreen(window) {
            Log.write("Fenster: \(target.name) ist schon im Vollbild – Maximieren übersprungen")
            return true
        }
        unminimize(window)

        guard let primary = NSScreen.screens.first else { return false }
        let screen = currentScreen()
        let visible = screen.visibleFrame
        // AppKit: Ursprung unten links. Accessibility: Ursprung oben links am Hauptbildschirm.
        var origin = CGPoint(x: visible.minX, y: primary.frame.maxY - visible.maxY)
        var size = CGSize(width: visible.width, height: visible.height)
        guard let positionValue = AXValueCreate(.cgPoint, &origin),
              let sizeValue = AXValueCreate(.cgSize, &size) else { return false }

        let e1 = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, positionValue)
        let e2 = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeValue)
        // Manche Apps begrenzen die Größe abhängig von der Position → Position nochmal setzen.
        _ = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, positionValue)
        Log.write("Fenster: \(target.name) maximiert (Position: \(e1.rawValue), Größe: \(e2.rawValue))")
        return e1 == .success || e2 == .success
    }

    private static func fullscreen(_ target: Target) async -> Bool {
        guard let window = await waitForWindow(of: target.app) else {
            Log.write("Fenster: \(target.name) – kein Fenster gefunden (Vollbild)")
            return false
        }
        if isFullScreen(window) {
            Log.write("Fenster: \(target.name) ist schon im Vollbild")
            return true
        }
        unminimize(window)

        let err = AXUIElementSetAttributeValue(window, "AXFullScreen" as CFString, kCFBooleanTrue)
        try? await Task.sleep(nanoseconds: 900_000_000)
        if isFullScreen(window) {
            Log.write("Fenster: \(target.name) im Vollbild ✓")
            return true
        }

        // Plan B: den grünen Fenster-Knopf drücken
        if let button = copyElement(window, "AXFullScreenButton") {
            let pressErr = AXUIElementPerformAction(button, kAXPressAction as CFString)
            try? await Task.sleep(nanoseconds: 900_000_000)
            let ok = isFullScreen(window) || pressErr == .success
            Log.write("Fenster: \(target.name) Vollbild per Knopf (AXFullScreen: \(err.rawValue), Knopf: \(pressErr.rawValue), ok: \(ok))")
            return ok
        }
        Log.write("Fenster: \(target.name) Vollbild fehlgeschlagen (AXFullScreen: \(err.rawValue))")
        return err == .success
    }

    // MARK: Hilfsfunktionen

    /// Wartet (bis ~10 s), bis die App ein normales Fenster hat.
    private static func waitForWindow(of app: NSRunningApplication, timeout: TimeInterval = 10) async -> AXUIElement? {
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 1.5) // hängende Apps sollen uns nicht blockieren
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if app.isTerminated { return nil }
            if let window = standardWindow(of: element) { return window }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        // Zur Not irgendein Fenster nehmen
        return copyElement(element, kAXMainWindowAttribute) ?? windows(of: element).first
    }

    private static func standardWindow(of appElement: AXUIElement) -> AXUIElement? {
        if let main = copyElement(appElement, kAXMainWindowAttribute), isStandard(main) { return main }
        if let focused = copyElement(appElement, kAXFocusedWindowAttribute), isStandard(focused) { return focused }
        return windows(of: appElement).first { isStandard($0) }
    }

    private static func windows(of appElement: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &value) == .success,
              let list = value as? [AXUIElement] else { return [] }
        return list
    }

    private static func isStandard(_ window: AXUIElement) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXSubroleAttribute as CFString, &value) == .success,
              let subrole = value as? String else { return false }
        return subrole == (kAXStandardWindowSubrole as String)
    }

    private static func isFullScreen(_ window: AXUIElement) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, "AXFullScreen" as CFString, &value) == .success,
              let flag = value as? Bool else { return false }
        return flag
    }

    private static func unminimize(_ window: AXUIElement) {
        var value: CFTypeRef?
        if AXUIElementCopyAttributeValue(window, kAXMinimizedAttribute as CFString, &value) == .success,
           let minimized = value as? Bool, minimized {
            _ = AXUIElementSetAttributeValue(window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
    }

    private static func copyElement(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeBitCast(value, to: AXUIElement.self)
    }

    /// Der Bildschirm, auf dem gerade die Maus ist (sonst der Hauptbildschirm).
    private static func currentScreen() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
            ?? NSScreen.main ?? NSScreen.screens[0]
    }
}
