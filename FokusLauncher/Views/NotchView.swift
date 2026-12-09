import SwiftUI
import UniformTypeIdentifiers

// MARK: - Die Insel

/// Inhalt des unsichtbaren Notch-Panels: eine schwarze Insel, die weich aus der Notch herauswächst.
struct NotchView: View {
    @EnvironmentObject private var controller: NotchController
    @EnvironmentObject private var pomodoro: PomodoroTimer
    @EnvironmentObject private var inbox: InboxStore

    private let space = NamedCoordinateSpace.named("notchRoot")

    var body: some View {
        island
            .frame(width: controller.panelSize.width, height: controller.panelSize.height, alignment: .top)
            .coordinateSpace(space)
            .onPreferenceChange(IslandFrameKey.self) { frame in
                MainActor.assumeIsolated { NotchController.shared.updateIslandFrame(frame) }
            }
            .ignoresSafeArea()
            .environment(\.colorScheme, .dark)
            .foregroundStyle(.white)
    }

    // MARK: Form & Größe

    private var bottomRadius: CGFloat {
        if controller.isOpen { return 30 }
        return controller.toast != nil ? 18 : 10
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
        if controller.toast != nil { width = max(width, 340) }
        return width
    }

    /// nil = so hoch wie der Inhalt (aufgeklappt)
    private var islandHeight: CGFloat? {
        if controller.isOpen { return nil }
        return controller.notchSize.height + (controller.toast != nil ? 28 : 0)
    }

    private static var contentTransition: AnyTransition {
        .asymmetric(
            insertion: AnyTransition.opacity
                .combined(with: .scale(scale: 0.9, anchor: .top))
                .combined(with: .modifier(active: BlurModifier(radius: 10), identity: BlurModifier(radius: 0)))
                .animation(NotchController.spring.delay(0.07)),
            removal: AnyTransition.opacity
                .combined(with: .scale(scale: 0.96, anchor: .top))
                .animation(.easeOut(duration: 0.14))
        )
    }

    private var island: some View {
        ZStack(alignment: .top) {
            if controller.isOpen {
                expandedContent
                    .padding(.top, controller.notchSize.height + 8)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 18)
                    .frame(width: NotchController.expandedWidth)
                    .transition(Self.contentTransition)
            } else {
                collapsedContent
                    .transition(.opacity.animation(.easeInOut(duration: 0.18)))
            }
        }
        .frame(width: islandWidth, height: islandHeight, alignment: .top)
        .background(islandShape.fill(Color.black))
        .clipShape(islandShape)
        .shadow(color: Color.black.opacity(controller.isOpen ? 0.45 : 0), radius: 18, y: 8)
        .contentShape(islandShape)
        .background(
            GeometryReader { geo in
                Color.clear.preference(key: IslandFrameKey.self, value: geo.frame(in: space))
            }
        )
        .onDrop(of: [.fileURL, .url, .plainText, .utf8PlainText], isTargeted: $controller.isDropTargeted) { providers in
            let ok = inbox.handleDrop(providers)
            if ok { controller.showToast("In der Inbox ✓") }
            return ok
        }
        .animation(NotchController.spring, value: pomodoro.isActive)
    }

    // MARK: Zusammengeklappt

    /// Symbol links neben der Notch, Restzeit rechts; darunter ggf. eine kurze Meldung.
    private var collapsedContent: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if pomodoro.isActive {
                    Image(systemName: pomodoro.phase.symbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(pomodoro.phase == .focus ? Color.orange : Color.green)
                        .frame(width: NotchController.earWidth)
                }
                Color.clear.frame(width: controller.notchSize.width)
                if pomodoro.isActive {
                    Text(pomodoro.timeString)
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .frame(width: NotchController.earWidth)
                }
            }
            .opacity(pomodoro.isActive && !pomodoro.isRunning ? 0.45 : 1)
            .frame(height: controller.notchSize.height)

            if let toast = controller.toast {
                Text(toast)
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 18)
                    .frame(height: 26)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Aufgeklappt

    @ViewBuilder
    private var expandedContent: some View {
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

struct IslandFrameKey: PreferenceKey {
    static let defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        value = nextValue()
    }
}

struct BlurModifier: ViewModifier {
    let radius: CGFloat
    func body(content: Content) -> some View {
        content.blur(radius: radius)
    }
}

// MARK: - Hauptinhalt

struct MainIslandContent: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            IslandHeader()
            ProfileGrid()
            LeftoverBanner()
            PomodoroBlock()
            InboxBlock()
        }
    }
}

struct IslandHeader: View {
    @EnvironmentObject private var controller: NotchController
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var inbox: InboxStore

    private var statusText: String {
        if let toast = controller.toast { return toast }
        if state.runningProfileID != nil { return "Starte …" }
        let first = state.status.components(separatedBy: .newlines).first ?? ""
        if !first.isBlank { return first }
        if let id = state.activeProfileID, let profile = state.config.profiles.first(where: { $0.id == id }) {
            return "\(profile.name) ist aktiv"
        }
        return ""
    }

    var body: some View {
        HStack(spacing: 8) {
            FocusMark(size: 18)
            Text("Fokus")
                .font(.system(size: 15, weight: .semibold, design: .rounded))
            if state.runningProfileID != nil {
                ProgressView().controlSize(.mini)
            }
            Text(statusText)
                .font(.caption)
                .foregroundStyle(Color.white.opacity(0.55))
                .lineLimit(1)
                .truncationMode(.tail)
                .help(state.status)
            Spacer(minLength: 8)

            if !state.accessibilityGranted {
                IslandIconButton(symbol: "exclamationmark.triangle.fill", tint: .orange,
                                 help: "Bedienungshilfen-Recht fehlt (nötig für Vollbild/Maximieren und zum Erkennen offener Fenster). Klicken zum Erlauben.") {
                    state.requestAccessibility()
                }
            }
            if !state.hotKeyProblems.isEmpty {
                IslandIconButton(symbol: "keyboard", tint: .orange,
                                 help: "Schon belegte Tastenkürzel: " + state.hotKeyProblems.joined(separator: ", ")) {
                    controller.collapseNow()
                    state.showSettings()
                }
            }
            IslandIconButton(symbol: "tray.full.fill", badge: inbox.openCount, help: "Inbox-Fenster öffnen") {
                controller.collapseNow()
                state.showInbox()
            }
            IslandIconButton(symbol: "gearshape.fill", help: "Einstellungen") {
                controller.collapseNow()
                state.showSettings()
            }
        }
    }
}

// MARK: Profile

struct ProfileGrid: View {
    @EnvironmentObject private var controller: NotchController
    @EnvironmentObject private var state: AppState

    static let tints: [Color] = [
        Color(red: 0.47, green: 0.42, blue: 1.0),
        Color(red: 0.20, green: 0.78, blue: 0.66),
        .orange, .pink, .blue, .yellow,
    ]

    var body: some View {
        let profiles = state.config.profiles
        if profiles.isEmpty {
            Text("Noch keine Profile – leg im Zahnrad eins an.")
                .font(.caption)
                .foregroundStyle(Color.white.opacity(0.5))
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10),
                                     count: max(1, min(profiles.count, 3))),
                      spacing: 10) {
                ForEach(Array(profiles.enumerated()), id: \.element.id) { index, profile in
                    ProfileTile(profile: profile,
                                tint: Self.tints[index % Self.tints.count],
                                isActive: state.activeProfileID == profile.id,
                                isRunning: state.runningProfileID == profile.id) {
                        controller.collapseNow()
                        state.runProfile(id: profile.id)
                    }
                }
            }
        }
    }
}

struct ProfileTile: View {
    let profile: FocusProfile
    let tint: Color
    let isActive: Bool
    let isRunning: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(tint.opacity(isActive ? 0.9 : 0.25))
                    Image(systemName: profile.symbol)
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(isActive ? Color.black : tint)
                }
                .frame(width: 40, height: 40)

                VStack(alignment: .leading, spacing: 2) {
                    Text(profile.name)
                        .font(.system(size: 17, weight: .semibold, design: .rounded))
                        .lineLimit(1)
                    Text(profile.hotKey.enabled ? profile.hotKey.display : "kein Kürzel")
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(Color.white.opacity(0.5))
                }
                Spacer(minLength: 0)
                if isRunning {
                    ProgressView().controlSize(.small)
                } else if isActive {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.green)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 64)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(isActive ? AnyShapeStyle(tint.opacity(0.28)) : AnyShapeStyle(Color.white.opacity(0.09)))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.white.opacity(hovering ? 0.28 : 0.06), lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(PressableStyle())
        .onHover { hovering = $0 }
        .help("\(profile.name) starten")
    }
}

struct LeftoverBanner: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        if !state.leftoverApps.isEmpty {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.orange)
                Text("Noch offen: " + state.leftoverApps.joined(separator: ", "))
                    .font(.caption)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 6)
                Button("Erzwingen") { state.forceQuitLeftovers() }
                    .buttonStyle(ChipButtonStyle(tint: .orange, filled: true))
                    .help("Hart beenden – ungespeicherte Änderungen gehen dabei verloren")
            }
            .padding(8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.orange.opacity(0.15)))
        }
    }
}

// MARK: Pomodoro

struct PomodoroBlock: View {
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var pomodoro: PomodoroTimer
    @State private var showCustom = false

    private var color: Color { pomodoro.phase == .focus ? .orange : .green }

    private var selectedPreset: PomodoroPreset {
        showCustom ? .custom : state.config.pomodoro.preset
    }

    private var subtitle: String {
        let s = state.config.pomodoro
        if !pomodoro.isActive {
            let rounds = s.totalRounds > 0 ? " · \(s.totalRounds) Runden" : ""
            return "\(s.focusMinutes)/\(s.shortBreakMinutes) Min.\(rounds)"
        }
        if s.totalRounds > 0 { return "Runde \(pomodoro.currentRound)/\(s.totalRounds)" }
        return "Runde \(pomodoro.currentRound)"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                ring

                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 6) {
                        Text(pomodoro.isActive ? pomodoro.phase.title : "Pomodoro")
                            .font(.system(size: 14, weight: .semibold, design: .rounded))
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(Color.white.opacity(0.5))
                            .lineLimit(1)
                    }
                    HStack(spacing: 5) {
                        ForEach(PomodoroPreset.allCases) { preset in
                            Button {
                                select(preset)
                            } label: {
                                Text(preset.label)
                            }
                            .buttonStyle(ChipButtonStyle(tint: .orange, filled: selectedPreset == preset))
                        }
                    }
                }

                Spacer(minLength: 4)

                HStack(spacing: 8) {
                    IslandIconButton(symbol: pomodoro.isRunning ? "pause.fill" : "play.fill", size: 36,
                                     tint: color, filled: true,
                                     help: "Start/Pause (\(state.config.pomodoroHotKey.display))") {
                        pomodoro.toggle()
                    }
                    IslandIconButton(symbol: "forward.end.fill", help: "Phase überspringen") {
                        pomodoro.skip()
                    }
                    .disabled(!pomodoro.isActive)
                    .opacity(pomodoro.isActive ? 1 : 0.4)
                    IslandIconButton(symbol: "arrow.counterclockwise", help: "Zurücksetzen") {
                        pomodoro.reset()
                    }
                }
            }

            if showCustom {
                customEditor
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.06)))
    }

    private var ring: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.12), lineWidth: 5)
            Circle()
                .trim(from: 0, to: pomodoro.isActive ? pomodoro.progress : 0)
                .stroke(color, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.linear(duration: 1), value: pomodoro.progress)
            Text(pomodoro.timeString)
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 6)
        }
        .frame(width: 54, height: 54)
        .opacity(pomodoro.isActive && !pomodoro.isRunning ? 0.6 : 1)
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
                CompactStepper(title: "Fokus", value: $state.config.pomodoro.focusMinutes,
                               range: 5...180, step: 5, unit: "Min.")
                CompactStepper(title: "Pause", value: $state.config.pomodoro.shortBreakMinutes,
                               range: 1...30, step: 1, unit: "Min.")
                CompactStepper(title: "Lange Pause", value: $state.config.pomodoro.longBreakMinutes,
                               range: 5...60, step: 5, unit: "Min.")
            }
            HStack(spacing: 6) {
                CompactStepper(title: "Lange Pause nach", value: $state.config.pomodoro.sessionsUntilLongBreak,
                               range: 2...8, step: 1, unit: "Runden")
                CompactStepper(title: "Runden gesamt", value: $state.config.pomodoro.totalRounds,
                               range: 0...12, step: 1, unit: "", zeroLabel: "endlos")
            }
        }
    }
}

/// Kleiner −/+ Regler für die Insel.
struct CompactStepper: View {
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
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.5))
                .lineLimit(1)
            HStack(spacing: 4) {
                stepButton("minus") { value = max(range.lowerBound, value - step) }
                    .disabled(value <= range.lowerBound)
                Text(valueText)
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(maxWidth: .infinity)
                stepButton("plus") { value = min(range.upperBound, value + step) }
                    .disabled(value >= range.upperBound)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.07)))
    }

    private func stepButton(_ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.white.opacity(0.12)))
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
    }
}

// MARK: Inbox

struct InboxBlock: View {
    @EnvironmentObject private var controller: NotchController
    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var inbox: InboxStore
    @State private var text = ""
    @FocusState private var fieldFocused: Bool

    private var openItems: [InboxItem] {
        Array(inbox.items.filter { !$0.done }.prefix(3))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Label("Inbox", systemImage: "tray.full")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                Text("· Dateien & Links hierher ziehen")
                    .font(.caption2)
                    .foregroundStyle(Color.white.opacity(0.4))
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button {
                    controller.collapseNow()
                    state.showInbox()
                } label: {
                    Text("Alle (\(inbox.openCount))")
                }
                .buttonStyle(ChipButtonStyle())
            }

            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill")
                    .foregroundStyle(Color.white.opacity(0.5))
                TextField("Notiz oder Link … (#Fach ordnet zu)", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 13))
                    .focused($fieldFocused)
                    .onSubmit(add)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.08)))
            .onChange(of: fieldFocused) { _, focused in
                controller.isEditingText = focused
            }
            .onDisappear { controller.isEditingText = false }

            if openItems.isEmpty {
                Text("Alles erledigt ✓")
                    .font(.caption)
                    .foregroundStyle(Color.white.opacity(0.45))
            } else {
                VStack(spacing: 2) {
                    ForEach(openItems) { item in
                        IslandInboxRow(item: item)
                    }
                }
            }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.06)))
    }

    private func add() {
        guard !text.isBlank else { return }
        inbox.addText(text)
        text = ""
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
                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(item.done ? Color.green : Color.white.opacity(0.5))
            }
            .buttonStyle(.plain)
            .help("Als erledigt abhaken")

            Image(systemName: item.symbol)
                .font(.system(size: 11))
                .foregroundStyle(Color.white.opacity(0.5))
                .frame(width: 14)

            Button {
                inbox.open(item)
            } label: {
                Text(item.title)
                    .font(.system(size: 12.5))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(item.kind == .note ? "Klicken kopiert die Notiz" : "Öffnen")

            if let subject = item.subject {
                SubjectBadge(subject: subject)
            }

            Button {
                inbox.toggleReadLater(item)
            } label: {
                Image(systemName: item.readLater ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 11))
                    .foregroundStyle(item.readLater ? Color.yellow : Color.white.opacity(0.35))
            }
            .buttonStyle(.plain)
            .help("Später lesen – öffnet sich automatisch beim Uni-Start")
        }
        .padding(.vertical, 3)
    }
}

// MARK: - Ja/Nein-Frage

struct QuitQuestionView: View {
    @EnvironmentObject private var controller: NotchController
    let question: NotchController.QuitQuestion

    private var countText: String {
        question.names.count == 1 ? "Diese App wird beendet:" : "Diese \(question.names.count) Apps werden beendet:"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "xmark.app.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(Color.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Andere Fenster schließen?")
                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                    Text(countText)
                        .font(.caption)
                        .foregroundStyle(Color.white.opacity(0.6))
                }
            }

            Text(question.names.joined(separator: " · "))
                .font(.callout)
                .foregroundStyle(Color.white.opacity(0.85))
                .lineLimit(4)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                Button {
                    controller.answerQuestion(false)
                } label: {
                    Text("Nein")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                        .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
                .keyboardShortcut(.cancelAction)

                Button {
                    controller.answerQuestion(true)
                } label: {
                    Text("Ja, schließen")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.black)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(Capsule().fill(Color.orange))
                        .contentShape(Capsule())
                }
                .buttonStyle(PressableStyle())
                .keyboardShortcut(.defaultAction)
            }

            Text("⏎ = Ja  ·  esc = Nein  ·  ohne Antwort nach 30 s: Nein")
                .font(.caption2)
                .foregroundStyle(Color.white.opacity(0.45))
                .frame(maxWidth: .infinity)
        }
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
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "square.and.pencil")
                    .foregroundStyle(Color.yellow)
                Text("Schnelle Notiz")
                    .font(.system(size: 15, weight: .semibold, design: .rounded))
                Spacer()
                Text("⏎ speichern · esc schließen")
                    .font(.caption2)
                    .foregroundStyle(Color.white.opacity(0.45))
            }

            TextField("Gedanke, Aufgabe oder Link … (#Fach)", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.1)))
                .focused($focused)
                .onSubmit(save)
                .onExitCommand { controller.closeQuickNote() }

            if !state.config.subjects.isEmpty {
                HStack(spacing: 5) {
                    ForEach(Array(state.config.subjects.prefix(6)), id: \.self) { subject in
                        Button {
                            addTag(subject)
                        } label: {
                            Text("#" + subject)
                        }
                        .buttonStyle(ChipButtonStyle())
                    }
                }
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
        controller.showToast("Notiz in der Inbox ✓")
    }
}

// MARK: - Drop-Zone

struct DropZoneView: View {
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: "tray.and.arrow.down.fill")
                .font(.system(size: 34))
                .symbolEffect(.pulse)
            Text("Loslassen → Inbox")
                .font(.system(size: 16, weight: .semibold, design: .rounded))
            Text("Dateien, PDFs, Links oder Text")
                .font(.caption)
                .foregroundStyle(Color.white.opacity(0.5))
        }
        .frame(maxWidth: .infinity)
        .frame(height: 150)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.white.opacity(0.45), style: StrokeStyle(lineWidth: 2, dash: [7]))
        )
    }
}

// MARK: - Bausteine

/// Das Logo: ein Fokus-Punkt mit Ring.
struct FocusMark: View {
    var size: CGFloat = 18

    static let gradient = LinearGradient(
        colors: [Color(red: 0.62, green: 0.58, blue: 1.0), Color(red: 0.82, green: 0.55, blue: 1.0)],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(Self.gradient, lineWidth: max(1.5, size * 0.12))
            Circle()
                .fill(Self.gradient)
                .frame(width: size * 0.38, height: size * 0.38)
        }
        .frame(width: size, height: size)
    }
}

struct IslandIconButton: View {
    let symbol: String
    var size: CGFloat = 28
    var tint: Color = .white
    var filled = false
    var badge = 0
    var help = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(filled ? Color.black : tint)
                .frame(width: size, height: size)
                .background(Circle().fill(filled ? tint : Color.white.opacity(0.12)))
                .overlay(alignment: .topTrailing) {
                    if badge > 0 {
                        Text(badge > 99 ? "99+" : "\(badge)")
                            .font(.system(size: 9, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.white)
                            .padding(.horizontal, 4)
                            .frame(minWidth: 15, minHeight: 15)
                            .background(Capsule().fill(Color.red))
                            .offset(x: 5, y: -4)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(PressableStyle())
        .help(help)
    }
}

struct ChipButtonStyle: ButtonStyle {
    var tint: Color = .white
    var filled = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .semibold, design: .rounded))
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundStyle(filled ? Color.black : Color.white.opacity(0.85))
            .background(Capsule().fill(filled ? tint : Color.white.opacity(0.1)))
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
