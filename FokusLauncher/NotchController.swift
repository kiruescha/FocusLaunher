import AppKit
import SwiftUI

/// Die "Dynamic Island" an der Kamera-Notch.
///
/// Aufbau: Ein festes, unsichtbares Panel (560 pt breit) liegt oben mittig über der Notch.
/// Darin wächst eine schwarze "Insel" aus der Notch heraus. Wo keine Insel ist, gehen
/// Mausklicks einfach durch (das Panel ignoriert dann Maus-Ereignisse).
/// - zusammengeklappt: genau so groß wie die Notch; bei laufendem Pomodoro mit "Ohren" (Symbol + Restzeit)
/// - Maus drauf: wächst weich nach unten auf (Profile, Pomodoro, Inbox)
/// - Dateien/Links drauf ziehen: landen in der Inbox
/// - Ja/Nein-Frage vor dem Schließen von Apps, kurze Meldungen (Toast), schnelle Notiz
@MainActor
final class NotchController: ObservableObject {
    static let shared = NotchController()

    /// Die Feder-Animation für alles, was die Insel wachsen oder schrumpfen lässt (fest, ohne Nachwippen).
    static var spring: Animation { Theme.spring }

    static let panelWidth: CGFloat = 580
    static let expandedWidth: CGFloat = 520
    static let earWidth: CGFloat = 84

    struct QuitQuestion: Identifiable, Equatable {
        let id = UUID()
        let names: [String]
        let deadline: Date
    }

    struct Toast: Equatable {
        let text: String
        let status: CheckStatus
    }

    /// Fortschritt eines laufenden Profil-Starts (für die Anzeige in der Insel).
    struct RunStatus: Equatable {
        let profileName: String
        var step: Int
        let total: Int
        var label: String
    }

    @Published private(set) var isExpanded = false
    @Published var isDropTargeted = false {
        didSet {
            guard isDropTargeted != oldValue else { return }
            if isDropTargeted { expand() } else { scheduleCollapse() }
        }
    }
    @Published private(set) var notchSize = CGSize(width: 200, height: 32)
    @Published private(set) var panelSize = CGSize(width: 580, height: 752)
    @Published private(set) var question: QuitQuestion?
    /// In der Frage angehakte Apps (abgewählte bleiben offen)
    @Published var questionSelection: Set<String> = []
    @Published private(set) var toast: Toast?
    @Published private(set) var runStatus: RunStatus?
    @Published private(set) var isQuickNoteActive = false
    /// Ein Textfeld in der Insel wird gerade bearbeitet → nicht automatisch zuklappen.
    var isEditingText = false
    /// Per Tastenkürzel geöffnet: bleibt offen, bis die Maus einmal drauf war und wieder weg ist.
    private var isPinned = false
    private var loggedFirstHover = false

    private var panel: NotchPanel?
    private weak var state: AppState?
    private var isHovering = false
    /// Wie viele Abfragen hintereinander die Maus schon an der Notch ist (gegen versehentliches Aufklappen)
    private var insideTicks = 0
    /// Rahmen der Insel in View-Koordinaten (Ursprung oben links im Panel).
    private var islandFrame: CGRect = .zero
    private var collapseTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var questionTimeout: Task<Void, Never>?
    private var questionContinuation: CheckedContinuation<[String], Never>?
    private var quickNoteOpenedAt = Date.distantPast
    private var mouseTimer: Timer?
    private var screenObserver: NSObjectProtocol?

    private init() {}

    /// Ist die Insel gerade groß (aufgeklappt)?
    var isOpen: Bool { isExpanded || isDropTargeted || question != nil || isQuickNoteActive }

    /// Hat die Insel gerade den Tastatur-Fokus?
    private var panelIsKey: Bool { panel?.isKeyWindow ?? false }

    /// Solange etwas davon aktiv ist, klappt die Insel nicht von selbst zu.
    /// (Textfelder halten sie nur offen, solange man wirklich darin tippt, d.h. die Insel den Fokus hat.)
    private var isHeld: Bool {
        question != nil || isDropTargeted || isQuickNoteActive || isPinned || (isEditingText && panelIsKey)
    }

    // MARK: Start / Stopp

    func start(state: AppState) {
        guard panel == nil else { return }
        self.state = state

        let panel = NotchPanel(contentRect: NSRect(x: 0, y: 0, width: panelSize.width, height: panelSize.height),
                               styleMask: [.borderless, .nonactivatingPanel],
                               backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        // Über der Menüleiste, damit die Insel wirklich in der Notch sitzt
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.appearance = NSAppearance(named: .darkAqua)

        let root = NotchView()
            .environmentObject(self)
            .environmentObject(state)
            .environmentObject(state.pomodoro)
            .environmentObject(state.inbox)
        let hosting = FirstClickHostingView(rootView: root)
        hosting.sizingOptions = []
        hosting.autoresizingMask = [.width, .height]
        panel.contentView = hosting
        self.panel = panel

        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { NotchController.shared.updateFrame() }
        }

        // Maus-Position ~20× pro Sekunde prüfen: so wissen wir, ob sie über der Insel ist,
        // ohne dass das große unsichtbare Panel Klicks auf andere Fenster abfängt.
        let timer = Timer(timeInterval: 0.05, repeats: true) { _ in
            MainActor.assumeIsolated { NotchController.shared.pollMouse() }
        }
        RunLoop.main.add(timer, forMode: .common)
        mouseTimer = timer

        updateFrame()
        panel.orderFrontRegardless()
        let screen = Self.targetScreen()
        Log.write("Notch-Panel gestartet: Bildschirm \(screen?.localizedName ?? "?"), Notch \(Int(notchSize.width))×\(Int(notchSize.height)), "
                  + "safeAreaTop \(Int(screen?.safeAreaInsets.top ?? 0)), Panel \(panel.frame), sichtbar \(panel.isVisible)")
    }

    func stop() {
        mouseTimer?.invalidate()
        mouseTimer = nil
        panel?.orderOut(nil)
        panel = nil
        if let screenObserver { NotificationCenter.default.removeObserver(screenObserver) }
        screenObserver = nil
    }

    // MARK: Auf- und Zuklappen

    func expand() {
        collapseTask?.cancel()
        collapseTask = nil
        guard !isExpanded else { return }
        withAnimation(Self.spring) { isExpanded = true }
    }

    /// Per Tastenkürzel auf-/zuklappen (falls man die Notch mit der Maus nicht trifft).
    func togglePanel() {
        if isExpanded {
            collapseNow()
        } else {
            isPinned = true
            expand()
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                guard let self, self.isPinned else { return }
                self.isPinned = false
                if !self.isHovering { self.scheduleCollapse(after: 0) }
            }
        }
    }

    /// Sofort zuklappen (z.B. nach Klick auf ein Profil).
    func collapseNow() {
        isPinned = false
        collapseTask?.cancel()
        collapseTask = nil
        isEditingText = false
        withAnimation(Self.spring) {
            isExpanded = false
            isQuickNoteActive = false
        }
        giveFocusBack()
    }

    private func scheduleCollapse(after delay: Double = 0.6) {
        collapseTask?.cancel()
        collapseTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            guard let self, !Task.isCancelled else { return }
            self.collapseTask = nil
            guard !self.isHovering, !self.isHeld, self.isExpanded else { return }
            // Während eine Maustaste gedrückt ist (Klick/Ziehen), nie zuklappen
            if NSEvent.pressedMouseButtons != 0 { self.scheduleCollapse(after: 0.3); return }
            withAnimation(Self.spring) { self.isExpanded = false }
            self.giveFocusBack()
        }
    }

    /// War die Insel das aktive Tastatur-Fenster, bekommt die vorherige App den Fokus zurück.
    private func giveFocusBack() {
        guard let panel, panel.isKeyWindow else { return }
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    private func makeKey() {
        guard let panel else { return }
        panel.makeKeyAndOrderFront(nil)
    }

    // MARK: Ja/Nein-Frage

    /// Fragt in der Insel, welche der genannten Apps geschlossen werden sollen.
    /// Alle sind vorausgewählt; einzelne lassen sich abwählen. ⏎ = schließen, esc = nichts schließen.
    /// Ohne Antwort gilt nach 30 Sekunden „nichts schließen“. Gibt die gewählten Namen zurück.
    func askToQuit(_ names: [String]) async -> [String] {
        // Eine noch offene Frage wird mit "nichts" beendet.
        if let pending = questionContinuation {
            questionContinuation = nil
            pending.resume(returning: [])
        }
        questionTimeout?.cancel()
        collapseTask?.cancel()
        collapseTask = nil

        let q = QuitQuestion(names: names, deadline: Date().addingTimeInterval(30))
        questionSelection = Set(names)
        withAnimation(Self.spring) {
            isQuickNoteActive = false
            question = q
            isExpanded = true
        }
        makeKey()

        questionTimeout = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 30_000_000_000)
            guard let self, !Task.isCancelled, self.question?.id == q.id else { return }
            Log.write("Nachfrage: keine Antwort nach 30 s → nichts schließen")
            self.answerQuestion(false)
        }

        return await withCheckedContinuation { (continuation: CheckedContinuation<[String], Never>) in
            self.questionContinuation = continuation
        }
    }

    func toggleQuestionItem(_ name: String) {
        if questionSelection.contains(name) { questionSelection.remove(name) } else { questionSelection.insert(name) }
    }

    func answerQuestion(_ approve: Bool) {
        questionTimeout?.cancel()
        questionTimeout = nil
        let chosen = approve ? (question?.names.filter { questionSelection.contains($0) } ?? []) : []
        let continuation = questionContinuation
        questionContinuation = nil
        withAnimation(Self.spring) { question = nil }
        continuation?.resume(returning: chosen)
        if isHovering {
            // Maus ist noch drüber: offen lassen
        } else {
            scheduleCollapse(after: 0.5)
        }
        if !isHeld, !isHovering { giveFocusBack() }
    }

    // MARK: Profil-Fortschritt

    func setRunStatus(_ status: RunStatus?) {
        withAnimation(Self.spring) { runStatus = status }
    }

    // MARK: Toast

    /// Kurze Meldung als kleine Insel unter der Notch (ca. 2,8 Sekunden).
    func showToast(_ text: String, status: CheckStatus = .ok) {
        toastTask?.cancel()
        withAnimation(Self.spring) { toast = Toast(text: text, status: status) }
        toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: status == .ok ? 2_800_000_000 : 5_000_000_000)
            guard let self, !Task.isCancelled else { return }
            withAnimation(Self.spring) { self.toast = nil }
        }
    }

    // MARK: Schnelle Notiz

    /// Klappt die Insel mit einem Textfeld auf: ⏎ legt die Notiz in die Inbox, esc schließt.
    func showQuickNote() {
        guard question == nil else { return }
        collapseTask?.cancel()
        collapseTask = nil
        quickNoteOpenedAt = Date()
        withAnimation(Self.spring) {
            isQuickNoteActive = true
            isExpanded = true
        }
        makeKey()
    }

    func closeQuickNote() {
        guard isQuickNoteActive else { return }
        withAnimation(Self.spring) { isQuickNoteActive = false }
        if isHovering {
            // offen lassen
        } else {
            withAnimation(Self.spring) { isExpanded = false }
            giveFocusBack()
        }
    }

    // MARK: Maus

    /// Wird von der View gemeldet, sobald sich die Größe der Insel ändert.
    func updateIslandFrame(_ frame: CGRect) {
        islandFrame = frame
    }

    private func pollMouse() {
        guard let panel else { return }
        var f = islandFrame
        if f.width <= 0 || f.height <= 0 {
            // Noch keine Größe von der View gemeldet: Notch-Bereich oben mittig annehmen
            f = CGRect(x: (panel.frame.width - notchSize.width) / 2, y: 0,
                       width: notchSize.width, height: notchSize.height)
        }
        var onScreen = NSRect(x: panel.frame.minX + f.minX,
                              y: panel.frame.maxY - f.maxY,
                              width: f.width, height: f.height)
        if isOpen {
            // Aufgeklappt: großzügig den ganzen Insel-Bereich zählen – unabhängig davon,
            // ob die View ihre neue Größe schon gemeldet hat.
            let width = Self.expandedWidth + 24
            let height = max(f.height, notchSize.height + 300) + 12
            let open = NSRect(x: panel.frame.midX - width / 2, y: panel.frame.maxY - height,
                              width: width, height: height)
            onScreen = onScreen.union(open)
        }
        let inside = onScreen.insetBy(dx: -6, dy: -6).contains(NSEvent.mouseLocation)

        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }

        // Zugeklappt erst aufklappen, wenn die Maus zwei Abfragen (~0,1 s) an der Notch bleibt –
        // so klappt nichts auf, wenn man nur vorbeifährt. Mit gedrückter Maustaste (Ziehen) sofort.
        insideTicks = inside ? insideTicks + 1 : 0
        if inside, !isHovering, !isOpen, insideTicks < 2, NSEvent.pressedMouseButtons == 0 { return }

        if inside != isHovering {
            isHovering = inside
            if !inside { isPinned = false }
            if inside, !loggedFirstHover {
                loggedFirstHover = true
                Log.write("Maus an der Notch erkannt ✓")
            }
            if inside { expand() } else { scheduleCollapse() }
            return
        }

        guard !inside else { return }
        // Schnelle Notiz verlassen (woanders hingeklickt)? Dann zuklappen.
        if isQuickNoteActive, !panelIsKey, Date().timeIntervalSince(quickNoteOpenedAt) > 1.5 {
            closeQuickNote()
        }
        // Etwas hielt die Insel offen und ist jetzt vorbei → nachträglich zuklappen.
        if isExpanded, !isHeld, collapseTask == nil {
            scheduleCollapse()
        }
    }

    // MARK: Vorschaubilder

    /// Nur für die Vorschaubilder im Build (`--snapshot`): setzt den Anzeigezustand direkt.
    func setPreviewState(expanded: Bool = false, toast: Toast? = nil, run: RunStatus? = nil,
                         question names: [String]? = nil, deselected: Set<String> = [], quickNote: Bool = false) {
        isExpanded = expanded
        self.toast = toast
        runStatus = run
        if let names {
            question = QuitQuestion(names: names, deadline: Date().addingTimeInterval(24))
            questionSelection = Set(names).subtracting(deselected)
        } else {
            question = nil
        }
        isQuickNoteActive = quickNote
    }

    func setPreviewNotch(_ size: CGSize) {
        notchSize = size
    }

    // MARK: Position

    func updateFrame() {
        guard let panel, let screen = Self.targetScreen() else { return }
        let notch = Self.notchSize(on: screen)
        if notch != notchSize { notchSize = notch }

        let size = CGSize(width: Self.panelWidth, height: notch.height + 720)
        if size != panelSize { panelSize = size }

        let frame = NSRect(x: (screen.frame.midX - size.width / 2).rounded(),
                           y: screen.frame.maxY - size.height,
                           width: size.width, height: size.height)
        panel.setFrame(frame, display: true)
    }

    /// Hat der Bildschirm der Insel eine Kamera-Notch?
    var hasNotch: Bool { (Self.targetScreen()?.safeAreaInsets.top ?? 0) > 0 }

    var screenName: String { Self.targetScreen()?.localizedName ?? "Bildschirm" }

    private static func targetScreen() -> NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }

    private static func notchSize(on screen: NSScreen) -> CGSize {
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            let width = screen.frame.width - left.width - right.width
            return CGSize(width: max(width, 120), height: screen.safeAreaInsets.top)
        }
        // Bildschirm ohne Notch: kleine Insel oben in der Mitte der Menüleiste
        return CGSize(width: 180, height: NSStatusBar.system.thickness)
    }
}

/// Nimmt schon den ersten Klick an, auch wenn das Panel noch nicht aktiv ist.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class NotchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    /// macOS schiebt Fenster sonst unter die Menüleiste – die Insel soll aber IN der Notch sitzen.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var canBecomeMain: Bool { false }
}
