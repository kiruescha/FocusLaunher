import SwiftUI
import UniformTypeIdentifiers

// MARK: - Die Insel

/// Inhalt des unsichtbaren Notch-Panels: eine Graphit-Insel, die fest aus der Notch herausfährt.
struct NotchView: View {
    @EnvironmentObject private var controller: NotchController
    @EnvironmentObject private var inbox: InboxStore

    private let space = NamedCoordinateSpace.named("notchRoot")

    var body: some View {
        IslandShell()
            .background(
                GeometryReader { geo in
                    Color.clear.preference(key: IslandFrameKey.self, value: geo.frame(in: space))
                }
            )
            .onDrop(of: [.fileURL, .url, .plainText, .utf8PlainText], isTargeted: $controller.isDropTargeted) { providers in
                let ok = inbox.handleDrop(providers)
                if ok { controller.showToast("In der Inbox abgelegt") }
                return ok
            }
            .frame(width: controller.panelSize.width, height: controller.panelSize.height, alignment: .top)
            .coordinateSpace(space)
            .onPreferenceChange(IslandFrameKey.self) { frame in
                MainActor.assumeIsolated { NotchController.shared.updateIslandFrame(frame) }
            }
            .ignoresSafeArea()
            .environment(\.colorScheme, .dark)
            .foregroundStyle(Theme.text)
    }
}

/// Die Insel selbst (Form, Größe, Inhalt). Wird auch für die Vorschaubilder benutzt.
struct IslandShell: View {
    @EnvironmentObject private var controller: NotchController
    @EnvironmentObject private var pomodoro: PomodoroTimer

    private var hasStrip: Bool { controller.runStatus != nil || controller.toast != nil }

    private var bottomRadius: CGFloat {
        if controller.isOpen { return Theme.radiusIsland }
        return hasStrip ? 14 : 10
    }

    private var islandShape: UnevenRoundedRectangle {
        UnevenRoundedRectangle(topLeadingRadius: 0,
                               bottomLeadingRadius: bottomRadius,
                               bottomTrailingRadius: bottomRadius,
                               topTrailingRadius: 0,
                               style: .continuous)
    }

    private var islandWidth: CGFloat {
        if controller.isOpen { return NotchController.expandedWidth }
        var width = controller.notchSize.width
        if pomodoro.isActive { width += 2 * NotchController.earWidth }
        if hasStrip { width = max(width, 380) }
        return width
    }

    /// nil = so hoch wie der Inhalt (aufgeklappt)
    private var islandHeight: CGFloat? {
        if controller.isOpen { return nil }
        return controller.notchSize.height + (hasStrip ? 30 : 0)
    }

    private static var contentTransition: AnyTransition {
        .asymmetric(
            insertion: .opacity.animation(.easeOut(duration: 0.16).delay(0.05)),
            removal: .opacity.animation(.easeOut(duration: 0.1))
        )
    }

    var body: some View {
        ZStack(alignment: .top) {
            if controller.isOpen {
                ExpandedIsland()
                    .padding(.top, controller.notchSize.height + 6)
                    .padding(.horizontal, 14)
                    .padding(.bottom, 12)
                    .frame(width: NotchController.expandedWidth)
                    .transition(Self.contentTransition)
            } else {
                CollapsedIsland()
                    .transition(.opacity.animation(.easeInOut(duration: 0.14)))
            }
        }
        .frame(width: islandWidth, height: islandHeight, alignment: .top)
        .background(islandShape.fill(Theme.body))
        .overlay(
            // Haarlinie an Seiten und unten – oben verschwindet sie im Bildschirmrand
            islandShape
                .strokeBorder(Theme.line.opacity(controller.isOpen ? 1 : 0), lineWidth: 1)
                .mask(VStack(spacing: 0) {
                    Color.clear.frame(height: controller.notchSize.height)
                    Color.black
                })
        )
        .clipShape(islandShape)
        .shadow(color: Color.black.opacity(controller.isOpen ? 0.55 : 0), radius: 22, y: 10)
        .contentShape(islandShape)
        .animation(NotchController.spring, value: pomodoro.isActive)
    }
}

struct IslandFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}

// MARK: - Zusammengeklappt

/// Links neben der Notch: LED + Phase, rechts: Restzeit. Darunter ggf. Fortschritt oder Meldung.
struct CollapsedIsland: View {
    @EnvironmentObject private var controller: NotchController
    @EnvironmentObject private var pomodoro: PomodoroTimer

    private var phaseColor: Color { pomodoro.phase == .focus ? Theme.signal : Theme.ok }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if pomodoro.isActive {
                    HStack(spacing: 6) {
                        LED(color: pomodoro.isRunning ? phaseColor : Theme.warn, isOn: true, size: 6,
                            pulsing: !pomodoro.isRunning)
                        Engraved(pomodoro.phase.shortTitle, size: 8.5, color: Theme.textDim)
                    }
                    .frame(width: NotchController.earWidth)
                }
                Color.clear.frame(width: controller.notchSize.width)
                if pomodoro.isActive {
                    Text(pomodoro.timeString)
                        .font(Theme.mono(13, .semibold))
                        .monospacedDigit()
                        .foregroundStyle(pomodoro.isRunning ? Theme.text : Theme.textDim)
                        .frame(width: NotchController.earWidth)
                }
            }
            .frame(height: controller.notchSize.height)

            if let run = controller.runStatus {
                RunStrip(run: run)
                    .transition(.opacity)
            } else if let toast = controller.toast {
                HStack(spacing: 8) {
                    LED(color: Theme.color(toast.status), size: 6)
                    Text(toast.text)
                        .font(Theme.mono(10.5, .medium))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .padding(.horizontal, 16)
                .frame(height: 28)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Schmale Zeile mit dem Fortschritt eines Profil-Starts.
struct RunStrip: View {
    let run: NotchController.RunStatus

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                LED(color: Theme.signal, size: 6, pulsing: true)
                Engraved("\(run.profileName) · \(run.step + 1)/\(run.total)", size: 9.5, color: Theme.text)
                Engraved(run.label, size: 9.5, color: Theme.textDim)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(height: 26)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle().fill(Theme.line)
                    Rectangle().fill(Theme.signal)
                        .frame(width: geo.size.width * CGFloat(run.step + 1) / CGFloat(max(1, run.total)))
                }
            }
            .frame(height: 2)
            .padding(.horizontal, 14)
        }
        .animation(NotchController.spring, value: run.step)
    }
}

// MARK: - Aufgeklappt

struct ExpandedIsland: View {
    @EnvironmentObject private var controller: NotchController

    var body: some View {
        if controller.isDropTargeted {
            DropZoneView()
        } else if let question = controller.question {
            QuitQuestionView(question: question)
        } else if controller.isQuickNoteActive {
            QuickNoteView()
        } else {
            MainIslandContent()
        }
    }
}

struct MainIslandContent: View {
    @EnvironmentObject private var controller: NotchController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            IslandHeader().drawerIn(0)
            if let run = controller.runStatus {
                RunPanel(run: run).drawerIn(1)
            }
            ProfileModule().drawerIn(1)
            LeftoverBanner()
            TimerModule().drawerIn(2)
            InboxModule().drawerIn(3)
            Nameplate().drawerIn(4)
        }
    }
}

struct IslandHeader: View {
    @EnvironmentObject private var controller: NotchController
    @EnvironmentObject private var state: AppState

    private var statusText: String {
        if let toast = controller.toast { return toast.text }
        if state.runningProfileID != nil { return "Starte …" }
        let first = state.status.components(separatedBy: .newlines).first ?? ""
        if !first.isBlank { return first }
        if let id = state.activeProfileID, let profile = state.config.profiles.first(where: { $0.id == id }) {
            return "\(profile.name) ist aktiv"
        }
        return "Bereit"
    }

    var body: some View {
        HStack(spacing: 8) {
            FocusMark(size: 18)
            Engraved("Fokus", size: 11, color: Theme.text, weight: .bold)
            Rectangle().fill(Theme.line).frame(width: 1, height: 12)
            Text(statusText)
                .font(Theme.sans(11.5))
                .foregroundStyle(Theme.textDim)
                .lineLimit(1)
                .truncationMode(.tail)
                .help(state.status)
            Spacer(minLength: 8)
            IconKey(symbol: "tray.full", size: 24,
                    help: "Inbox-Fenster öffnen (\(state.config.inboxHotKey.display))") {
                controller.collapseNow()
                state.showInbox()
            }
            IconKey(symbol: "gearshape", size: 24, help: "Einstellungen") {
                controller.collapseNow()
                state.showSettings()
            }
        }
    }
}

// MARK: 01 Profil

struct ProfileModule: View {
    @EnvironmentObject private var controller: NotchController
    @EnvironmentObject private var state: AppState

    private var activeName: String? {
        guard let id = state.activeProfileID else { return nil }
        return state.config.profiles.first { $0.id == id }?.name
    }

    var body: some View {
        let profiles = state.config.profiles
        Module(number: "01", title: "Profil") {
            if profiles.isEmpty {
                Engraved("Noch keine Profile · im Zahnrad anlegen", size: 9, color: Theme.textFaint)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8),
                                         count: max(1, min(profiles.count, 3))),
                          spacing: 8) {
                    ForEach(profiles) { profile in
                        ProfileKey(profile: profile,
                                   isActive: state.activeProfileID == profile.id,
                                   isRunning: state.runningProfileID == profile.id) {
                            controller.collapseNow()
                            state.runProfile(id: profile.id)
                        }
                    }
                }
            }
        } trailing: {
            if let activeName {
                HStack(spacing: 5) {
                    LED(color: Theme.ok, size: 5)
                    Engraved("Aktiv: \(activeName)", size: 8.5, color: Theme.ok)
                }
            }
        }
    }
}

struct ProfileKey: View {
    let profile: FocusProfile
    let isActive: Bool
    let isRunning: Bool
    let action: () -> Void

    /// Kurzbeschreibung, was das Profil tut, z.B. „4 APPS · AUFRÄUMEN · TIMER“.
    static func summary(_ p: FocusProfile) -> String {
        var parts: [String] = []
        let apps = p.appsToOpen.filter { !$0.name.isBlank }.count
        if apps > 0 { parts.append("\(apps) \(apps == 1 ? "App" : "Apps")") }
        switch p.quitMode {
        case .allExceptKeep: parts.append("Aufräumen")
        case .listed where !p.appsToQuit.isEmpty: parts.append("Schließt \(p.appsToQuit.count)")
        default: break
        }
        if p.spotifyAction == .play { parts.append("Musik") }
        if p.startPomodoro { parts.append("Timer") }
        // Was das Profil abschaltet, steht kurz zusammen: „Musik/Timer aus“
        var off: [String] = []
        if p.spotifyAction == .pause { off.append("Musik") }
        if p.stopPomodoro { off.append("Timer") }
        if !off.isEmpty { parts.append(off.joined(separator: "/") + " aus") }
        return parts.isEmpty ? "Leer" : parts.joined(separator: " · ")
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                LED(color: isRunning ? Theme.signal : Theme.ok, isOn: isActive || isRunning, size: 6, pulsing: isRunning)
                Image(systemName: profile.symbol)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(isActive ? Theme.text : Theme.textDim)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(profile.name)
                            .font(Theme.sans(14, .semibold))
                            .foregroundStyle(Theme.text)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if profile.hotKey.enabled {
                            Keycap(text: profile.hotKey.display)
                        }
                    }
                    // Die Beschreibung bekommt die ganze Breite unter Name und Kürzel.
                    Engraved(Self.summary(profile), size: 7.5, color: Theme.textFaint)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 2)
        }
        .buttonStyle(KeyStyle(kind: .normal, height: 52, fullWidth: true, selected: isActive))
        .help("\(profile.name) starten")
    }
}

/// Fortschritt des laufenden Profil-Starts als Schrittleiste.
struct RunPanel: View {
    let run: NotchController.RunStatus

    var body: some View {
        Module(number: "▶", title: "Start: \(run.profileName)") {
            HStack(spacing: 4) {
                ForEach(Array(ProfileRunner.steps.enumerated()), id: \.offset) { index, name in
                    VStack(spacing: 5) {
                        Rectangle()
                            .fill(index < run.step ? Theme.ok : (index == run.step ? Theme.signal : Theme.line))
                            .frame(height: 3)
                        Engraved(name, size: 7, color: index == run.step ? Theme.text : Theme.textFaint)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        } trailing: {
            Engraved("\(run.step + 1)/\(run.total)", size: 8.5, color: Theme.signal)
        }
        .animation(NotchController.spring, value: run.step)
    }
}

struct LeftoverBanner: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        if !state.leftoverApps.isEmpty {
            HStack(spacing: 8) {
                LED(color: Theme.warn, size: 6, pulsing: true)
                Engraved("Noch offen", size: 8.5, color: Theme.warn)
                Text(state.leftoverApps.joined(separator: ", "))
                    .font(Theme.sans(11.5))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 6)
                Button("Erzwingen") { state.forceQuitLeftovers() }
                    .buttonStyle(KeyStyle(kind: .danger, height: 22))
                    .help("Hart beenden – ungespeicherte Änderungen gehen dabei verloren")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: Theme.radiusModule, style: .continuous).fill(Theme.surface))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.radiusModule, style: .continuous)
                    .strokeBorder(Theme.warn.opacity(0.45), lineWidth: 1)
            )
        }
    }
}

// MARK: 02 Timer

struct TimerModule: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var pomodoro: PomodoroTimer
    @State private var showCustom = false

    private var color: Color { pomodoro.phase == .focus ? Theme.signal : Theme.ok }

    private var selectedPreset: PomodoroPreset {
        showCustom ? .custom : state.config.pomodoro.preset
    }

    private var statusLine: String {
        let s = state.config.pomodoro
        if !pomodoro.isActive {
            let rounds = s.totalRounds > 0 ? " · \(s.totalRounds) Runden" : ""
            return "Bereit · \(s.focusMinutes)/\(s.shortBreakMinutes) min\(rounds)"
        }
        let round = s.totalRounds > 0 ? "Runde \(pomodoro.currentRound)/\(s.totalRounds)" : "Runde \(pomodoro.currentRound)"
        return "\(pomodoro.phase.title) · \(round)" + (pomodoro.isRunning ? "" : " · angehalten")
    }

    var body: some View {
        Module(number: "02", title: "Timer") {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 14) {
                    dial

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            LED(color: pomodoro.isRunning ? color : Theme.warn,
                                isOn: pomodoro.isActive, size: 6, pulsing: pomodoro.isActive && !pomodoro.isRunning)
                            Engraved(statusLine, size: 9, color: Theme.text)
                        }
                        HStack(spacing: 5) {
                            ForEach(PomodoroPreset.allCases) { preset in
                                SelectorKey(title: preset.label, selected: selectedPreset == preset) {
                                    select(preset)
                                }
                            }
                        }
                        HStack(spacing: 6) {
                            Button {
                                pomodoro.toggle()
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: pomodoro.isRunning ? "pause.fill" : "play.fill")
                                        .font(.system(size: 9, weight: .bold))
                                    Text(pomodoro.isRunning ? "PAUSE" : (pomodoro.isActive ? "WEITER" : "START"))
                                }
                                .frame(minWidth: 74)
                            }
                            .buttonStyle(KeyStyle(kind: .primary, height: 26))
                            .help("Start/Pause (\(state.config.pomodoroHotKey.display))")

                            IconKey(symbol: "plus", size: 26, help: "5 Minuten verlängern") {
                                pomodoro.extend(minutes: 5)
                            }
                            .disabled(!pomodoro.isActive)
                            IconKey(symbol: "forward.end.fill", size: 26, help: "Phase überspringen") {
                                pomodoro.skip()
                            }
                            .disabled(!pomodoro.isActive)
                            IconKey(symbol: "arrow.counterclockwise", size: 26, help: "Zurücksetzen") {
                                pomodoro.reset()
                            }
                            .disabled(!pomodoro.isActive)
                        }
                    }
                    Spacer(minLength: 0)
                }

                if showCustom {
                    customEditor
                        .transition(.opacity)
                }
            }
        } trailing: {
            TodayCounter()
        }
    }

    private var dial: some View {
        ZStack {
            TickDial(progress: pomodoro.isActive ? pomodoro.progress : 0, color: color, active: pomodoro.isActive)
            VStack(spacing: 2) {
                Text(pomodoro.timeString)
                    .font(Theme.mono(17, .semibold))
                    .monospacedDigit()
                    .foregroundStyle(pomodoro.isActive && !pomodoro.isRunning ? Theme.textDim : Theme.text)
                Engraved(pomodoro.phase.shortTitle, size: 7, color: pomodoro.isActive ? color : Theme.textFaint)
            }
        }
        .frame(width: 92, height: 92)
    }

    private func select(_ preset: PomodoroPreset) {
        if preset == .custom {
            withAnimation(NotchController.spring) { showCustom.toggle() }
        } else {
            withAnimation(NotchController.spring) { showCustom = false }
            state.config.pomodoro.apply(preset)
        }
    }

    private var customEditor: some View {
        VStack(spacing: 6) {
            HStack(spacing: 6) {
                MiniStepper(title: "Fokus", value: $state.config.pomodoro.focusMinutes, range: 5...180, step: 5, unit: "min")
                MiniStepper(title: "Pause", value: $state.config.pomodoro.shortBreakMinutes, range: 1...30, step: 1, unit: "min")
                MiniStepper(title: "Lange Pause", value: $state.config.pomodoro.longBreakMinutes, range: 5...60, step: 5, unit: "min")
            }
            HStack(spacing: 6) {
                MiniStepper(title: "Lange Pause nach", value: $state.config.pomodoro.sessionsUntilLongBreak,
                            range: 2...8, step: 1, unit: "R.")
                MiniStepper(title: "Runden gesamt", value: $state.config.pomodoro.totalRounds,
                            range: 0...12, step: 1, unit: "", zeroLabel: "∞")
            }
        }
    }
}

/// „HEUTE 1:40 h · 4 ●“ – aktualisiert sich jede Minute.
struct TodayCounter: View {
    @EnvironmentObject private var pomodoro: PomodoroTimer

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            HStack(spacing: 5) {
                Engraved("Heute", size: 8, color: Theme.textFaint)
                Engraved(TimeFormat.hoursMinutes(pomodoro.focusSecondsToday), size: 8.5, color: Theme.text)
                Engraved("· \(pomodoro.roundsToday) R.", size: 8.5, color: Theme.textDim)
            }
        }
    }
}

/// Kleiner −/+ Regler mit Anzeige.
struct MiniStepper: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var step: Int = 1
    var unit: String = ""
    var zeroLabel: String? = nil

    private var valueText: String {
        if value == 0, let zeroLabel { return zeroLabel }
        return unit.isEmpty ? "\(value)" : "\(value) \(unit)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Engraved(title, size: 7.5, color: Theme.textFaint)
            HStack(spacing: 4) {
                IconKey(symbol: "minus", size: 20) { value = max(range.lowerBound, value - step) }
                    .disabled(value <= range.lowerBound)
                Text(valueText)
                    .font(Theme.mono(11, .semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                IconKey(symbol: "plus", size: 20) { value = min(range.upperBound, value + step) }
                    .disabled(value >= range.upperBound)
            }
        }
        .padding(7)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: Theme.radiusKey, style: .continuous).fill(Theme.inset))
        .overlay(RoundedRectangle(cornerRadius: Theme.radiusKey, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
    }
}

// MARK: 03 Inbox

struct InboxModule: View {
    @EnvironmentObject private var controller: NotchController
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var inbox: InboxStore
    @State private var text = ""
    @FocusState private var fieldFocused: Bool

    private var openItems: [InboxItem] {
        Array(inbox.items.filter { !$0.done }.prefix(3))
    }

    var body: some View {
        Module(number: "03", title: "Inbox") {
            VStack(alignment: .leading, spacing: 8) {
                InsetField {
                    HStack(spacing: 8) {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.signal)
                        PlainField(prompt: "Notiz oder Link · #Fach ordnet zu", text: $text, focus: $fieldFocused, onSubmit: add)
                        Keycap(text: "⏎", dim: true)
                    }
                }
                .onChange(of: fieldFocused) { _, focused in
                    controller.isEditingText = focused
                }
                .onDisappear { controller.isEditingText = false }

                if openItems.isEmpty {
                    Engraved("Leer · Dateien und Links auf die Notch ziehen", size: 8.5, color: Theme.textFaint)
                        .padding(.vertical, 2)
                } else {
                    VStack(spacing: 0) {
                        ForEach(Array(openItems.enumerated()), id: \.element.id) { index, item in
                            if index > 0 { Hairline() }
                            IslandInboxRow(item: item)
                        }
                    }
                }
            }
        } trailing: {
            Button {
                controller.collapseNow()
                state.showInbox()
            } label: {
                Text("ALLE \(inbox.openCount)")
            }
            .buttonStyle(KeyStyle(kind: .quiet, height: 16))
        }
    }

    private func add() {
        guard !text.isBlank else { return }
        inbox.addText(text)
        text = ""
        controller.showToast("In der Inbox abgelegt")
    }
}

struct IslandInboxRow: View {
    @EnvironmentObject private var inbox: InboxStore
    let item: InboxItem

    var body: some View {
        HStack(spacing: 8) {
            Button {
                withAnimation(.easeOut(duration: 0.2)) { inbox.toggleDone(item) }
            } label: {
                SquareCheck(checked: item.done)
            }
            .buttonStyle(.plain)
            .help("Als erledigt abhaken")

            Image(systemName: item.symbol)
                .font(.system(size: 10))
                .foregroundStyle(Theme.textDim)
                .frame(width: 14)

            Button {
                inbox.open(item)
            } label: {
                Text(item.title)
                    .font(Theme.sans(12.5))
                    .foregroundStyle(Theme.text)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(item.kind == .note ? "Klicken kopiert die Notiz" : "Öffnen")

            if let subject = item.subject {
                SubjectTag(subject: subject)
            }

            Button {
                inbox.toggleReadLater(item)
            } label: {
                Image(systemName: item.readLater ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 10.5))
                    .foregroundStyle(item.readLater ? Theme.signal : Theme.textFaint)
            }
            .buttonStyle(.plain)
            .help("Später lesen – öffnet sich automatisch beim Uni-Start")
        }
        .padding(.vertical, 5)
    }
}

// MARK: Typenschild

struct Nameplate: View {
    @EnvironmentObject private var controller: NotchController
    @EnvironmentObject private var state: AppState

    var body: some View {
        let issues = state.checkIssues
        let worst = issues.map(\.status).max() ?? .ok
        HStack(spacing: 10) {
            Engraved("Fokus-Launcher", size: 7.5, color: Theme.textFaint)
            Engraved("Mod. \(Updater.currentVersion)", size: 7.5, color: Theme.textFaint)
            Spacer()
            Button {
                controller.collapseNow()
                state.showSettings(page: .check)
            } label: {
                HStack(spacing: 5) {
                    LED(color: Theme.color(worst), size: 5)
                    Engraved(issues.isEmpty ? "System OK" : "\(issues.count) \(issues.count == 1 ? "Hinweis" : "Hinweise")",
                             size: 7.5, color: issues.isEmpty ? Theme.textDim : Theme.color(worst))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(issues.isEmpty ? "Alles in Ordnung" : issues.map { "\($0.title): \($0.detail)" }.joined(separator: "\n"))
        }
        .padding(.horizontal, 2)
        .padding(.top, 2)
    }
}

// MARK: - Schließen-Frage

struct QuitQuestionView: View {
    @EnvironmentObject private var controller: NotchController
    let question: NotchController.QuitQuestion

    private var selectedCount: Int { question.names.filter { controller.questionSelection.contains($0) }.count }

    var body: some View {
        Module(number: "!", title: "Fenster schließen") {
            VStack(alignment: .leading, spacing: 10) {
                Text("Angehakte Apps werden beendet. Abwählen, was offen bleiben soll.")
                    .font(Theme.sans(12))
                    .foregroundStyle(Theme.textDim)

                if question.names.count > 10 {
                    ScrollView { grid }
                        .frame(height: 200)
                } else {
                    grid
                }

                HStack(spacing: 8) {
                    Button {
                        controller.answerQuestion(false)
                    } label: {
                        HStack(spacing: 6) {
                            Text("NICHTS SCHLIESSEN")
                            Keycap(text: "esc", dim: true)
                        }
                    }
                    .buttonStyle(KeyStyle(kind: .normal, height: 30, fullWidth: true))
                    .keyboardShortcut(.cancelAction)

                    Button {
                        controller.answerQuestion(true)
                    } label: {
                        HStack(spacing: 6) {
                            Text(selectedCount == 0 ? "WEITER OHNE SCHLIESSEN" : "\(selectedCount) SCHLIESSEN")
                            Text("⏎").font(Theme.mono(10, .bold))
                        }
                    }
                    .buttonStyle(KeyStyle(kind: .primary, height: 30, fullWidth: true))
                    .keyboardShortcut(.defaultAction)
                }
            }
        } trailing: {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = max(0, Int(question.deadline.timeIntervalSince(context.date).rounded(.up)))
                Readout(text: String(format: "%02d S", left), size: 9.5, color: left <= 10 ? Theme.warn : Theme.textDim)
            }
        }
    }
}

extension QuitQuestionView {
    fileprivate var grid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
            ForEach(question.names, id: \.self) { name in
                QuitItemKey(name: name, isOn: controller.questionSelection.contains(name)) {
                    controller.toggleQuestionItem(name)
                }
            }
        }
    }
}

struct QuitItemKey: View {
    let name: String
    let isOn: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                SquareCheck(checked: isOn, color: Theme.signal)
                Text(name)
                    .font(Theme.sans(12.5, .medium))
                    .foregroundStyle(isOn ? Theme.text : Theme.textDim)
                    .strikethrough(!isOn, color: Theme.textFaint)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
        }
        .buttonStyle(KeyStyle(kind: .normal, height: 28, fullWidth: true))
    }
}

// MARK: - Schnelle Notiz

struct QuickNoteView: View {
    @EnvironmentObject private var controller: NotchController
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var inbox: InboxStore
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        Module(number: "N", title: "Schnelle Notiz") {
            VStack(alignment: .leading, spacing: 10) {
                InsetField {
                    PlainField(prompt: "Gedanke, Aufgabe oder Link … (#Fach)", text: $text, size: 15, focus: $focused, onSubmit: save)
                        .onExitCommand { controller.closeQuickNote() }
                }

                if !state.config.subjects.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(Array(state.config.subjects.prefix(6)), id: \.self) { subject in
                            SelectorKey(title: "#" + subject.uppercased(), selected: text.contains("#" + subject), height: 22) {
                                addTag(subject)
                            }
                        }
                    }
                }
            }
        } trailing: {
            HStack(spacing: 4) {
                Keycap(text: "⏎ sichern")
                Keycap(text: "esc", dim: true)
            }
        }
        .background(
            // Unsichtbarer Knopf, damit esc auch im Textfeld sicher schließt
            Button("Schließen") { controller.closeQuickNote() }
                .keyboardShortcut(.cancelAction)
                .opacity(0)
                .allowsHitTesting(false)
        )
        .task {
            try? await Task.sleep(nanoseconds: 80_000_000)
            focused = true
        }
    }

    private func addTag(_ subject: String) {
        let tag = "#" + subject
        if !text.contains(tag) {
            text = text.isBlank ? tag + " " : text.trimmed + " " + tag
        }
        focused = true
    }

    private func save() {
        guard !text.isBlank else {
            controller.closeQuickNote()
            return
        }
        inbox.addText(text)
        text = ""
        controller.closeQuickNote()
        controller.showToast("Notiz in der Inbox")
    }
}

// MARK: - Ablagefläche

struct DropZoneView: View {
    var body: some View {
        ZStack {
            CornerMarks(length: 14)
                .stroke(Theme.signal, lineWidth: 1.5)
            VStack(spacing: 8) {
                Image(systemName: "arrow.down.to.line")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(Theme.signal)
                Engraved("Loslassen → Inbox", size: 12, color: Theme.text, weight: .bold)
                Engraved("Dateien · PDFs · Links · Text", size: 8.5, color: Theme.textDim)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 140)
        .padding(.bottom, 4)
    }
}
