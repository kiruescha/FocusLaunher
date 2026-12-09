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
    }

    /// Gibt `false` zurück, wenn das Kürzel schon belegt oder ungültig ist.
    @discardableResult
    func register(_ spec: HotKeySpec, action: @escaping () -> Void) -> Bool {
        installHandlerIfNeeded()
        guard spec.enabled, spec.hasModifier, let code = spec.keyCode else { return false }

        let id = nextID
        nextID += 1
        let hotKeyID = EventHotKeyID(signature: OSType(0x464F_4B55), id: id) // 'FOKU'
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(code, spec.carbonModifiers, hotKeyID,
                                         GetApplicationEventTarget(), 0, &ref)
        guard status == noErr, let ref else { return false }
        refs.append(ref)
        actions[id] = action
        return true
    }

    fileprivate func fire(_ id: UInt32) {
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
