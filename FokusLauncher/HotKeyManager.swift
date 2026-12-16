import AppKit
import Carbon
import Carbon.HIToolbox
import Foundation

/// Registriert systemweite Tastenkürzel über die Carbon-API.
/// Dafür braucht die App KEINE Bedienungshilfen-Berechtigung.
@MainActor
final class HotKeyManager {
    static let shared = HotKeyManager()

    private var refs: [EventHotKeyRef] = []
    private var actions: [UInt32: () -> Void] = [:]
    private var nextID: UInt32 = 1
    private var handlerInstalled = false

    private init() {}

    func unregisterAll() {
        for ref in refs {
            UnregisterEventHotKey(ref)
        }
        refs.removeAll()
        actions.removeAll()
        combos.removeAll()
    }

    /// Schon registrierte Kombinationen (Tastencode + Modifier), damit nichts doppelt belegt wird.
    private var combos: Set<UInt64> = []

    /// Gibt `false` zurück, wenn das Kürzel schon belegt oder ungültig ist.
    @discardableResult
    func register(_ spec: HotKeySpec, action: @escaping () -> Void) -> Bool {
        installHandlerIfNeeded()
        guard spec.enabled, spec.hasModifier, let code = spec.effectiveKeyCode else { return false }

        let combo = (UInt64(code) << 32) | UInt64(spec.carbonModifiers)
        guard !combos.contains(combo) else { return false }

        let id = nextID
        nextID += 1
        let hotKeyID = EventHotKeyID(signature: OSType(0x464F_4B55), id: id) // 'FOKU'
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(code, spec.carbonModifiers, hotKeyID,
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        refs.append(ref)
        combos.insert(combo)
        actions[id] = action
        return true
    }

    /// Während ein Kürzel aufgenommen wird, sollen die alten nicht auslösen.
    private(set) var isSuspended = false

    func suspend() { isSuspended = true }
    func resume() { isSuspended = false }

    fileprivate func fire(_ id: UInt32) {
        guard !isSuspended else { return }
        actions[id]?()
    }

    private func installHandlerIfNeeded() {
        guard !handlerInstalled else { return }
        handlerInstalled = true

        var eventType = EventTypeSpec(eventClass: OSType(kEventClassKeyboard),
                                      eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), hotKeyEventHandler, 1, &eventType, nil, nil)
    }
}

/// C-Callback für gedrückte Tastenkürzel (bewusst außerhalb der Klasse, damit er nicht an den Main-Actor gebunden ist).
private func hotKeyEventHandler(_ nextHandler: EventHandlerCallRef?,
                                _ event: EventRef?,
                                _ userData: UnsafeMutableRawPointer?) -> OSStatus {
    var hotKeyID = EventHotKeyID()
    let err = GetEventParameter(event,
                                EventParamName(kEventParamDirectObject),
                                EventParamType(typeEventHotKeyID),
                                nil,
                                MemoryLayout<EventHotKeyID>.size,
                                nil,
                                &hotKeyID)
    guard err == noErr else { return err }
    let id = hotKeyID.id
    Task { @MainActor in
        HotKeyManager.shared.fire(id)
    }
    return noErr
}

// MARK: - Tastaturlayout

/// Übersetzt zwischen Tastencodes und Beschriftungen im aktuellen Tastaturlayout
/// (damit z.B. auf einer deutschen Tastatur „Z“ auch die Taste mit dem Z ist).
@MainActor
enum KeyLayout {
    /// Sondertasten, die keine Schriftzeichen liefern
    static let specialNames: [Int: String] = [
        kVK_Return: "↩", kVK_Tab: "⇥", kVK_Space: "SPACE", kVK_Delete: "⌫", kVK_Escape: "ESC",
        kVK_ForwardDelete: "⌦", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
        kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
        kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
        kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        kVK_F13: "F13", kVK_F14: "F14", kVK_F15: "F15", kVK_F16: "F16", kVK_F17: "F17", kVK_F18: "F18",
        kVK_F19: "F19", kVK_F20: "F20",
    ]

    /// Beschriftung einer Taste ohne Modifier, z.B. 6 → "Y" (US) bzw. "Z" (Deutsch).
    static func label(for keyCode: Int) -> String? {
        if let special = specialNames[keyCode] { return special }
        guard let text = translate(keyCode), !text.isEmpty,
              text.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) }) else { return nil }
        return text.uppercased()
    }

    /// Sucht die Taste mit dieser Beschriftung im aktuellen Layout.
    static func keyCode(for label: String) -> Int? {
        let wanted = label.uppercased()
        if let special = specialNames.first(where: { $0.value == wanted }) { return special.key }
        guard wanted.count == 1 else { return nil }
        for code in 0..<128 where specialNames[code] == nil {
            if translate(code)?.uppercased() == wanted { return code }
        }
        return nil
    }

    private static func translate(_ keyCode: Int) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue()
                ?? TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let raw = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(raw).takeUnretainedValue() as Data
        return data.withUnsafeBytes { buffer -> String? in
            guard let layout = buffer.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var deadKeys: UInt32 = 0
            var chars = [UniChar](repeating: 0, count: 4)
            var length = 0
            let status = UCKeyTranslate(layout, UInt16(keyCode), UInt16(kUCKeyActionDisplay), 0,
                                        UInt32(LMGetKbdType()), OptionBits(1 << kUCKeyTranslateNoDeadKeysBit),
                                        &deadKeys, chars.count, &length, &chars)
            guard status == noErr, length > 0 else { return nil }
            return String(utf16CodeUnits: chars, count: length)
        }
    }
}
