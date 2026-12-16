import AppKit
import Carbon.HIToolbox
import Combine
import SwiftUI

// MARK: - Fenster

/// Einstellungen im selben Bedienfeld-Design wie die Insel:
/// links die nummerierten Bereiche, rechts Module.
struct SettingsView: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        HStack(spacing: 0) {
            SettingsSidebar()
                .frame(width: 214)
            Hairline(vertical: true)
            detail
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(Theme.body)
        .foregroundStyle(Theme.text)
        .environment(\.colorScheme, .dark)
        .tint(Theme.signal)
        .frame(minWidth: 780, minHeight: 540)
    }

    @ViewBuilder
    private var detail: some View {
        switch state.settingsPage {
        case .check:
            SettingsPageView(number: "01", title: "Systemcheck") { CheckPage() }
        case .timer:
            SettingsPageView(number: "02", title: "Timer") { TimerPage() }
        case .keys:
            SettingsPageView(number: "03", title: "Tastenkürzel") { KeysPage() }
        case .inbox:
            SettingsPageView(number: "04", title: "Inbox") { InboxPage() }
        case .system:
            SettingsPageView(number: "05", title: "System & Updates") { SystemPage() }
        case .profile(let id):
            if let index = state.config.profiles.firstIndex(where: { $0.id == id }) {
                SettingsPageView(number: "P\(index + 1)", title: "Profil \(state.config.profiles[index].name)") {
                    ProfileEditor(profile: state.binding(forProfile: id)) {
                        state.deleteProfile(id: id)
                        state.settingsPage = .check
                    }
                }
                .id(id)
            } else {
                SettingsPageView(number: "01", title: "Systemcheck") { CheckPage() }
            }
        }
    }
}

struct SettingsPageView<Content: View>: View {
    let number: String
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Engraved(number, size: 11, color: Theme.signal, weight: .bold)
                Engraved(title, size: 11, color: Theme.text, weight: .bold)
                Spacer()
            }
            .padding(.horizontal, 18)
            .frame(height: 44)
            Hairline()
            ScrollArea {
                VStack(alignment: .leading, spacing: 12) {
                    content
                }
                .padding(18)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

// MARK: - Seitenleiste

struct SettingsSidebar: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 9) {
                FocusMark(size: 22)
                VStack(alignment: .leading, spacing: 2) {
                    Engraved("Fokus-Launcher", size: 9.5, color: Theme.text, weight: .bold)
                    Engraved("Mod. \(Updater.currentVersion)", size: 7.5, color: Theme.textFaint)
                }
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            Hairline()

            ScrollArea {
                VStack(alignment: .leading, spacing: 2) {
                    Engraved("Gerät", size: 7.5, color: Theme.textFaint)
                        .padding(.horizontal, 8).padding(.top, 12).padding(.bottom, 4)
                    let worst = state.checkIssues.map(\.status).max() ?? .ok
                    SidebarKey(number: "01", title: "Systemcheck", page: .check, led: Theme.color(worst))
                    SidebarKey(number: "02", title: "Timer", page: .timer)
                    SidebarKey(number: "03", title: "Tastenkürzel", page: .keys,
                               led: state.hotKeyProblems.isEmpty ? nil : Theme.warn)
                    SidebarKey(number: "04", title: "Inbox", page: .inbox)
                    SidebarKey(number: "05", title: "System & Updates", page: .system)

                    Engraved("Profile", size: 7.5, color: Theme.textFaint)
                        .padding(.horizontal, 8).padding(.top, 14).padding(.bottom, 4)
                    ForEach(Array(state.config.profiles.enumerated()), id: \.element.id) { index, profile in
                        SidebarKey(number: "P\(index + 1)", title: profile.name, page: .profile(profile.id),
                                   led: state.activeProfileID == profile.id ? Theme.ok : nil)
                    }
                    Button {
                        state.settingsPage = .profile(state.addProfile())
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "plus").font(.system(size: 9, weight: .bold))
                            Text("PROFIL")
                            Spacer(minLength: 0)
                        }
                    }
                    .buttonStyle(KeyStyle(kind: .quiet, height: 26, fullWidth: true))
                    .padding(.top, 4)
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 10)
            }

            Hairline()
            HStack(spacing: 6) {
                Keycap(text: AppState.panelHotKey.display)
                Engraved("Insel auf/zu", size: 7.5, color: Theme.textFaint)
            }
            .padding(.horizontal, 14)
            .frame(height: 34)
        }
        .background(Theme.surface.opacity(0.55))
    }
}

struct SidebarKey: View {
    @EnvironmentObject private var state: AppState
    let number: String
    let title: String
    let page: SettingsPage
    var led: Color? = nil

    var body: some View {
        let selected = state.settingsPage == page
        Button {
            state.settingsPage = page
        } label: {
            HStack(spacing: 8) {
                Engraved(number, size: 8.5, color: selected ? Theme.signal : Theme.textFaint)
                    .frame(width: 18, alignment: .leading)
                Text(title)
                    .font(Theme.sans(12.5, selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Theme.text : Theme.textDim)
                    .lineLimit(1)
                Spacer(minLength: 0)
                if let led { LED(color: led, size: 5) }
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(
                RoundedRectangle(cornerRadius: Theme.radiusKey, style: .continuous)
                    .fill(selected ? Theme.key : Color.clear)
            )
            .overlay(alignment: .leading) {
                if selected {
                    Rectangle().fill(Theme.signal).frame(width: 2, height: 14)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 01 Systemcheck

struct CheckPage: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject private var updater = Updater.shared
    private let refreshTimer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()
    @State private var tick = 0

    var body: some View {
        let checks = state.systemChecks
        let issues = checks.filter { $0.status != .ok }
        Module(number: "A", title: "Status") {
            VStack(spacing: 0) {
                ForEach(Array(checks.enumerated()), id: \.element.id) { index, check in
                    if index > 0 { Hairline() }
                    HStack(spacing: 10) {
                        LED(color: Theme.color(check.status), size: 7)
                        Engraved(check.title, size: 9, color: Theme.text)
                            .frame(width: 128, alignment: .leading)
                        Text(check.detail)
                            .font(Theme.sans(12))
                            .foregroundStyle(Theme.textDim)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 8)
                        if let fix = check.fix {
                            Button(check.fixTitle.uppercased()) { state.perform(fix) }
                                .buttonStyle(KeyStyle(kind: check.status == .error ? .primary : .normal, height: 24))
                        }
                    }
                    .padding(.vertical, 8)
                }
            }
        } trailing: {
            Engraved(issues.isEmpty ? "Alles in Ordnung" : "\(issues.count) offen", size: 8.5,
                     color: issues.isEmpty ? Theme.ok : Theme.warn)
        }
        .onAppear {
            state.refreshAccessibility()
            state.refreshNotificationStatus()
        }
        .onReceive(refreshTimer) { _ in
            state.refreshAccessibility()
            tick += 1
        }

        Module(number: "B", title: "Bedienung") {
            VStack(spacing: 0) {
                GuideRow(keys: "Maus an die Notch", text: "Die Insel fährt aus: Profile, Timer, Inbox.")
                Hairline()
                GuideRow(keys: AppState.panelHotKey.display, text: "Insel per Tastatur auf- und zuklappen.")
                ForEach(state.config.profiles.filter { $0.hotKey.enabled }) { profile in
                    Hairline()
                    GuideRow(keys: profile.hotKey.display, text: "Profil „\(profile.name)“ starten.")
                }
                if state.config.pomodoroHotKey.enabled {
                    Hairline()
                    GuideRow(keys: state.config.pomodoroHotKey.display, text: "Timer starten und pausieren.")
                }
                if state.config.quickNoteHotKey.enabled {
                    Hairline()
                    GuideRow(keys: state.config.quickNoteHotKey.display, text: "Schnelle Notiz in die Inbox.")
                }
                if state.config.inboxHotKey.enabled {
                    Hairline()
                    GuideRow(keys: state.config.inboxHotKey.display, text: "Inbox-Fenster öffnen.")
                }
                Hairline()
                GuideRow(keys: "Ziehen auf die Notch", text: "Dateien, Links und Text landen in der Inbox.")
            }
        }

        Module(number: "C", title: "Hilfe") {
            HStack(spacing: 8) {
                Button("PROTOKOLL ÖFFNEN") { state.openLog() }
                    .buttonStyle(KeyStyle(kind: .normal, height: 26))
                Button("DATEN-ORDNER") { state.revealConfigFolder() }
                    .buttonStyle(KeyStyle(kind: .normal, height: 26))
                Spacer()
                Text("Im Protokoll steht jeder Schritt eines Profil-Starts.")
                    .font(Theme.sans(11))
                    .foregroundStyle(Theme.textDim)
            }
        }
    }
}

struct GuideRow: View {
    let keys: String
    let text: String

    var body: some View {
        HStack(spacing: 12) {
            Keycap(text: keys)
                .frame(width: 150, alignment: .leading)
            Text(text)
                .font(Theme.sans(12))
                .foregroundStyle(Theme.textDim)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 7)
    }
}

// MARK: - 02 Timer

struct TimerPage: View {
    @EnvironmentObject private var state: AppState

    private var presetBinding: Binding<PomodoroPreset> {
        Binding(
            get: { state.config.pomodoro.preset },
            set: { preset in
                if preset != .custom { state.config.pomodoro.apply(preset) }
            }
        )
    }

    var body: some View {
        Module(number: "A", title: "Rhythmus") {
            VStack(alignment: .leading, spacing: 10) {
                SettingRow(title: "Vorlage", detail: "Fokus/Pause in Minuten. Eigene Werte stellst du unten ein.") {
                    SegmentKeys(options: PomodoroPreset.allCases.map { (value: $0, label: $0.label) },
                                selection: presetBinding)
                }
                HStack(spacing: 6) {
                    MiniStepper(title: "Fokus", value: $state.config.pomodoro.focusMinutes, range: 5...180, step: 5, unit: "min")
                    MiniStepper(title: "Kurze Pause", value: $state.config.pomodoro.shortBreakMinutes, range: 1...30, step: 1, unit: "min")
                    MiniStepper(title: "Lange Pause", value: $state.config.pomodoro.longBreakMinutes, range: 5...60, step: 5, unit: "min")
                }
                HStack(spacing: 6) {
                    MiniStepper(title: "Lange Pause nach", value: $state.config.pomodoro.sessionsUntilLongBreak,
                                range: 2...8, step: 1, unit: "Runden")
                    MiniStepper(title: "Runden gesamt", value: $state.config.pomodoro.totalRounds,
                                range: 0...12, step: 1, unit: "", zeroLabel: "endlos")
                }
            }
        }

        Module(number: "B", title: "Ablauf") {
            VStack(spacing: 0) {
                SwitchRow(title: "Pausen automatisch starten", isOn: $state.config.pomodoro.autoStartBreaks)
                Hairline()
                SwitchRow(title: "Nächste Fokus-Runde automatisch starten", isOn: $state.config.pomodoro.autoStartFocus)
                Hairline()
                SwitchRow(title: "Ton am Ende einer Phase", detail: "Dezent, leiser als der Systemton.",
                          isOn: $state.config.pomodoro.playSound)
            }
        }

        Text("Ein laufender Timer übersteht Neustart und Update: Die App merkt sich, wann die Phase endet.")
            .font(Theme.sans(11))
            .foregroundStyle(Theme.textDim)
    }
}

// MARK: - 03 Tastenkürzel

struct KeysPage: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        Module(number: "A", title: "Profile") {
            VStack(spacing: 0) {
                ForEach(Array(state.config.profiles.enumerated()), id: \.element.id) { index, profile in
                    if index > 0 { Hairline() }
                    HotKeyRow(name: profile.name, title: "\(profile.name) starten",
                              spec: state.binding(forProfile: profile.id).hotKey)
                }
            }
        }
        Module(number: "B", title: "Werkzeuge") {
            VStack(spacing: 0) {
                HotKeyRow(name: "Pomodoro", title: "Timer Start/Pause", spec: $state.config.pomodoroHotKey)
                Hairline()
                HotKeyRow(name: "Schnelle Notiz", title: "Schnelle Notiz", spec: $state.config.quickNoteHotKey)
                Hairline()
                HotKeyRow(name: "Inbox", title: "Inbox-Fenster", spec: $state.config.inboxHotKey)
                Hairline()
                SettingRow(title: "Insel auf/zu", detail: "Fest eingestellt, als Rückfall für die Maus.") {
                    Keycap(text: AppState.panelHotKey.display)
                }
                .padding(.vertical, 4)
            }
        }
        Text("Kürzel ändern: auf das Feld klicken und die neue Kombination drücken. esc bricht ab, ⌫ entfernt das Kürzel. Es zählt die Taste, wie sie auf deiner Tastatur beschriftet ist.")
            .font(Theme.sans(11))
            .foregroundStyle(Theme.textDim)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Eine Zeile mit Kürzel-Aufnahme und Konflikt-Anzeige.
struct HotKeyRow: View {
    @EnvironmentObject private var state: AppState
    let name: String
    let title: String
    @Binding var spec: HotKeySpec

    private var problem: String? {
        guard spec.enabled else { return nil }
        if let other = state.duplicateName(for: spec, excluding: name) { return "Gleiches Kürzel wie „\(other)“" }
        if state.hotKeyProblems.contains(where: { $0.hasPrefix(name + " (") }) {
            return "Von einer anderen App oder macOS belegt"
        }
        return nil
    }

    var body: some View {
        HStack(spacing: 10) {
            LED(color: problem == nil ? Theme.ok : Theme.error, isOn: spec.enabled, size: 6)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Theme.sans(12.5, .medium))
                if let problem {
                    Text(problem)
                        .font(Theme.sans(11))
                        .foregroundStyle(Theme.error)
                }
            }
            Spacer(minLength: 8)
            HotKeyRecorder(spec: $spec)
        }
        .padding(.vertical, 6)
    }
}

/// Nimmt eine Tastenkombination per Tastendruck auf.
@MainActor
final class HotKeyRecording: ObservableObject {
    @Published var isRecording = false
    @Published var hint: String?
    private var monitor: Any?
    private var resignObserver: NSObjectProtocol?

    func start(onResult: @escaping (HotKeySpec?) -> Void) {
        guard !isRecording else { return }
        isRecording = true
        hint = nil
        // Solange aufgenommen wird, dürfen die alten Kürzel nicht auslösen.
        HotKeyManager.shared.unregisterAll()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            guard let self else { return event }
            return self.handle(event, onResult: onResult)
        }
        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.stop() }
        }
    }

    func stop() {
        guard isRecording else { return }
        isRecording = false
        hint = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
        resignObserver = nil
        AppState.shared.registerHotKeys()
    }

    private func handle(_ event: NSEvent, onResult: (HotKeySpec?) -> Void) -> NSEvent? {
        let flags = event.modifierFlags.intersection([.control, .option, .command, .shift])
        let code = Int(event.keyCode)
        if flags.isEmpty, code == kVK_Escape {
            stop()
            return nil
        }
        if flags.isEmpty, code == kVK_Delete || code == kVK_ForwardDelete {
            onResult(nil)
            stop()
            return nil
        }
        guard flags.contains(.control) || flags.contains(.option) || flags.contains(.command) else {
            hint = "Mit ⌃, ⌥ oder ⌘ kombinieren"
            return nil
        }
        guard let label = KeyLayout.label(for: code) else {
            hint = "Diese Taste geht nicht"
            return nil
        }
        let spec = HotKeySpec(enabled: true, key: label,
                              control: flags.contains(.control), option: flags.contains(.option),
                              command: flags.contains(.command), shift: flags.contains(.shift),
                              keyCode: code)
        onResult(spec)
        stop()
        return nil
    }
}

struct HotKeyRecorder: View {
    @Binding var spec: HotKeySpec
    @StateObject private var recording = HotKeyRecording()

    var body: some View {
        HStack(spacing: 6) {
            if let hint = recording.hint {
                Text(hint)
                    .font(Theme.sans(11))
                    .foregroundStyle(Theme.warn)
            }
            Button {
                if recording.isRecording {
                    recording.stop()
                } else {
                    recording.start { result in
                        if let result {
                            spec = result
                        } else {
                            spec.enabled = false
                        }
                    }
                }
            } label: {
                Group {
                    if recording.isRecording {
                        Text("KOMBINATION DRÜCKEN …")
                    } else if spec.enabled {
                        KeyCombo(text: spec.display, size: 12, color: Theme.text)
                    } else {
                        Text("KEIN KÜRZEL")
                    }
                }
                .frame(minWidth: 96)
            }
            .buttonStyle(KeyStyle(kind: recording.isRecording ? .primary : .normal, height: 26))
            .help("Klicken und neue Tastenkombination drücken")

            IconKey(symbol: "xmark", size: 22, kind: .quiet, help: "Kürzel entfernen") {
                recording.stop()
                spec.enabled = false
            }
            .opacity(spec.enabled && !recording.isRecording ? 1 : 0)
            .disabled(!spec.enabled || recording.isRecording)
        }
        .onDisappear { recording.stop() }
    }
}

// MARK: - 04 Inbox

struct InboxPage: View {
    @EnvironmentObject private var state: AppState

    var body: some View {
        Module(number: "A", title: "Fächer") {
            VStack(alignment: .leading, spacing: 8) {
                StringListEditor(items: $state.config.subjects, placeholder: "z.B. Mathe", kind: .none)
                Text("Schreib „#Mathe“ in eine Notiz, dann wird sie dem Fach zugeordnet. Neue Fächer kommen automatisch dazu.")
                    .font(Theme.sans(11))
                    .foregroundStyle(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        Module(number: "B", title: "Fenster") {
            VStack(spacing: 0) {
                SwitchRow(title: "Inbox-Fenster immer im Vordergrund", isOn: $state.config.inboxFloating)
                Hairline()
                SettingRow(title: "Abgelegte Dateien", detail: "Kopien liegen im Ordner „Inbox-Dateien“.") {
                    Button("ORDNER ZEIGEN") { state.inbox.revealFolder() }
                        .buttonStyle(KeyStyle(kind: .normal, height: 24))
                }
            }
        }
    }
}

// MARK: - 05 System & Updates

struct SystemPage: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject private var updater = Updater.shared

    private var statusText: String {
        switch updater.phase {
        case .idle: return "Noch nicht geprüft"
        case .checking: return "Prüfe …"
        case .upToDate: return "Aktuell"
        case .available(let v): return "Version \(v) verfügbar"
        case .installing(let v): return "Installiere \(v) …"
        case .failed(let text): return text
        }
    }

    private var statusColor: Color {
        switch updater.phase {
        case .failed: return Theme.error
        case .available, .installing, .checking: return Theme.warn
        case .upToDate: return Theme.ok
        case .idle: return Theme.ledOff
        }
    }

    private var updateAvailable: Bool {
        if case .available = updater.phase { return true }
        return false
    }

    var body: some View {
        Module(number: "A", title: "Updates") {
            VStack(spacing: 0) {
                SettingRow(title: "Installierte Version") {
                    Readout(text: Updater.currentVersion, size: 11)
                }
                Hairline()
                SettingRow(title: "Status", detail: statusText) {
                    HStack(spacing: 8) {
                        LED(color: statusColor, size: 7)
                        if updateAvailable {
                            Button("JETZT INSTALLIEREN") { updater.install() }
                                .buttonStyle(KeyStyle(kind: .primary, height: 24))
                                .disabled(!Updater.canInstall)
                        }
                        Button("PRÜFEN") { updater.check(userInitiated: true) }
                            .buttonStyle(KeyStyle(kind: .normal, height: 24))
                    }
                }
                Hairline()
                SwitchRow(title: "Updates automatisch installieren",
                          detail: "Nie während ein Timer läuft. Prüfsumme wird kontrolliert.",
                          isOn: $state.config.autoUpdate)
                Hairline()
                SettingRow(title: "Quelle", detail: "GitHub: besitzer/repo") {
                    InsetField {
                        PlainField(prompt: "besitzer/repo", text: $state.config.updateRepo, size: 12)
                    }
                    .frame(width: 230)
                }
                if !Updater.canInstall {
                    Hairline()
                    HStack(spacing: 8) {
                        LED(color: Theme.warn, size: 6)
                        Text("Updates gehen nur, wenn die App im Programme-Ordner liegt (nicht beim Start aus Xcode).")
                            .font(Theme.sans(11))
                            .foregroundStyle(Theme.warn)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 6)
                }
            }
        }

        Module(number: "B", title: "Apps schließen") {
            SwitchRow(title: "Hängende Apps nach ein paar Sekunden erzwingen",
                      detail: "Ungespeicherte Änderungen gehen dann verloren. Ohne diese Option zeigt die Insel „Noch offen“ mit der Taste „Erzwingen“.",
                      isOn: $state.config.forceQuitStuckApps)
        }

        Module(number: "C", title: "Gerät") {
            VStack(spacing: 0) {
                SwitchRow(title: "Beim Anmelden automatisch starten", isOn: $state.launchAtLogin)
                Hairline()
                HStack(spacing: 8) {
                    Button("DATEN-ORDNER") { state.revealConfigFolder() }
                        .buttonStyle(KeyStyle(kind: .normal, height: 26))
                    Button("PROTOKOLL") { state.openLog() }
                        .buttonStyle(KeyStyle(kind: .normal, height: 26))
                    Spacer()
                    Button("FOKUS-LAUNCHER BEENDEN") { NSApp.terminate(nil) }
                        .buttonStyle(KeyStyle(kind: .danger, height: 26))
                }
                .padding(.top, 8)
            }
        }
    }
}

// MARK: - Profil bearbeiten

struct ProfileEditor: View {
    @EnvironmentObject private var state: AppState
    @Binding var profile: FocusProfile
    let onDelete: () -> Void
    @State private var confirmDelete = false
    @State private var previewTick = 0

    private var quitPreview: [String] {
        _ = previewTick
        return state.runner.appsToQuit(for: profile, readLater: profile.openReadLater ? state.inbox.readLaterItems : [])
            .compactMap(\.localizedName)
    }

    var body: some View {
        Module(number: "A", title: "Profil") {
            VStack(alignment: .leading, spacing: 0) {
                SettingRow(title: "Name") {
                    InsetField { PlainField(prompt: "Name", text: $profile.name) }
                        .frame(width: 230)
                }
                Hairline()
                SettingRow(title: "Symbol") {
                    HStack(spacing: 4) {
                        ForEach(FocusProfile.symbols, id: \.self) { symbol in
                            Button {
                                profile.symbol = symbol
                            } label: {
                                Image(systemName: symbol)
                                    .font(.system(size: 11, weight: .medium))
                                    .frame(width: 14)
                            }
                            .buttonStyle(KeyStyle(kind: .normal, height: 24, selected: profile.symbol == symbol, hPadding: 6))
                        }
                    }
                }
                Hairline()
                HotKeyRow(name: profile.name, title: "Tastenkürzel", spec: $profile.hotKey)
            }
        } trailing: {
            Button {
                state.runProfile(id: profile.id)
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "play.fill").font(.system(size: 8, weight: .bold))
                    Text("JETZT STARTEN")
                }
            }
            .buttonStyle(KeyStyle(kind: .primary, height: 20))
        }

        Module(number: "B", title: "Aufräumen") {
            VStack(alignment: .leading, spacing: 0) {
                SettingRow(title: "Beim Start") {
                    SegmentKeys(options: [(value: QuitMode.none, label: "NICHTS"),
                                          (value: QuitMode.listed, label: "BESTIMMTE"),
                                          (value: QuitMode.allExceptKeep, label: "ALLES AUSSER …")],
                                selection: $profile.quitMode)
                }
                switch profile.quitMode {
                case .none:
                    EmptyView()
                case .listed:
                    Hairline()
                    StringListEditor(title: "Diese Apps beenden", items: $profile.appsToQuit,
                                     placeholder: "App-Name, z.B. Discord", kind: .app)
                        .padding(.vertical, 8)
                case .allExceptKeep:
                    Hairline()
                    StringListEditor(title: "Ausnahmen – diese Apps nie schließen", items: $profile.appsToKeep,
                                     placeholder: "App-Name, z.B. Xcode", kind: .app)
                        .padding(.vertical, 8)
                    Hairline()
                    SwitchRow(title: "Nur Apps mit offenem Fenster schließen", isOn: $profile.onlyWindowedApps)
                }
                if profile.quitMode != .none {
                    Hairline()
                    SwitchRow(title: "Vorher nachfragen",
                              detail: "Die Insel zeigt die Liste, einzelne Apps lassen sich abwählen.",
                              isOn: $profile.confirmBeforeQuit)
                    Hairline()
                    HStack(alignment: .top, spacing: 10) {
                        Engraved("Würde jetzt schließen", size: 8, color: Theme.textFaint)
                            .padding(.top, 2)
                        Text(quitPreview.isEmpty ? "nichts" : quitPreview.joined(separator: ", "))
                            .font(Theme.sans(11.5))
                            .foregroundStyle(Theme.textDim)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 6)
                        IconKey(symbol: "arrow.clockwise", size: 22, help: "Aktualisieren") { previewTick += 1 }
                    }
                    .padding(.vertical, 8)
                }
                Hairline()
                SwitchRow(title: "Alle Finder-Fenster schließen", isOn: $profile.closeFinderWindows)
            }
        }

        Module(number: "C", title: "Öffnen") {
            VStack(alignment: .leading, spacing: 0) {
                AppLaunchListEditor(items: $profile.appsToOpen)
                    .padding(.bottom, 8)
                Hairline()
                SwitchRow(title: "„Später lesen“ aus der Inbox öffnen", isOn: $profile.openReadLater)
                Hairline()
                StringListEditor(title: "Dateien & Ordner", items: $profile.filesToOpen,
                                 placeholder: "~/Documents/Uni/Skript.pdf", kind: .file)
                    .padding(.vertical, 8)
                Hairline()
                StringListEditor(title: "Webseiten", items: $profile.urlsToOpen,
                                 placeholder: "https://moodle.meine-uni.de", kind: .none)
                    .padding(.vertical, 8)
                Hairline()
                SettingRow(title: "Browser für die Webseiten", detail: "Leer = Standard-Browser") {
                    HStack(spacing: 6) {
                        InsetField { PlainField(prompt: "Standard", text: $profile.browser) }
                            .frame(width: 160)
                        Button("WÄHLEN") {
                            if let app = Panels.pickApps().first { profile.browser = app }
                        }
                        .buttonStyle(KeyStyle(kind: .normal, height: 26))
                    }
                }
            }
        }

        Module(number: "D", title: "Musik & Extras") {
            VStack(alignment: .leading, spacing: 0) {
                SettingRow(title: "Spotify") {
                    SegmentKeys(options: [(value: SpotifyAction.none, label: "NICHTS"),
                                          (value: SpotifyAction.play, label: "PLAYLIST"),
                                          (value: SpotifyAction.pause, label: "PAUSIEREN")],
                                selection: $profile.spotifyAction)
                }
                if profile.spotifyAction == .play {
                    Hairline()
                    SettingRow(title: "Playlist-Link",
                               detail: !profile.spotifyPlaylist.isBlank && Spotify.uri(from: profile.spotifyPlaylist) == nil
                                   ? "Link nicht erkannt" : "Spotify: Playlist → ••• → Teilen → Link kopieren") {
                        InsetField { PlainField(prompt: "https://open.spotify.com/playlist/…", text: $profile.spotifyPlaylist) }
                            .frame(width: 300)
                    }
                }
                Hairline()
                SettingRow(title: "Kurzbefehl ausführen",
                           detail: "Z.B. ein Kurzbefehl mit „Fokus festlegen“ für „Nicht stören“.") {
                    InsetField { PlainField(prompt: "Name des Kurzbefehls", text: $profile.shortcutName) }
                        .frame(width: 230)
                }
                Hairline()
                SwitchRow(title: "Timer neu starten", isOn: $profile.startPomodoro)
                Hairline()
                SwitchRow(title: "Timer stoppen", isOn: $profile.stopPomodoro)
            }
        }

        HStack {
            Spacer()
            if confirmDelete {
                Text("„\(profile.name)“ wirklich löschen?")
                    .font(Theme.sans(12))
                    .foregroundStyle(Theme.textDim)
                Button("ABBRECHEN") { confirmDelete = false }
                    .buttonStyle(KeyStyle(kind: .normal, height: 26))
                Button("LÖSCHEN", action: onDelete)
                    .buttonStyle(KeyStyle(kind: .danger, height: 26))
            } else {
                Button("PROFIL LÖSCHEN") { confirmDelete = true }
                    .buttonStyle(KeyStyle(kind: .quiet, height: 26))
            }
        }
    }
}

// MARK: - Bausteine

/// Liste der Apps, die ein Profil öffnet – jeweils mit Fenster-Modus.
struct AppLaunchListEditor: View {
    @Binding var items: [AppLaunch]

    private static let modes: [(value: WindowMode, label: String)] = [
        (value: .normal, label: "NORMAL"), (value: .maximized, label: "MAX"),
        (value: .fullscreen, label: "VOLLBILD"), (value: .background, label: "HINTERGR."),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Engraved("Apps öffnen", size: 8, color: Theme.textFaint)
            ForEach(Array(items.indices), id: \.self) { index in
                HStack(spacing: 6) {
                    LED(color: Theme.snapshotMode || AppLocator.find(nameBinding(at: index).wrappedValue) != nil
                            ? Theme.ok : Theme.warn,
                        isOn: !nameBinding(at: index).wrappedValue.isBlank, size: 6)
                        .help("Grün = App gefunden")
                    InsetField { PlainField(prompt: "App-Name, z.B. Goodnotes", text: nameBinding(at: index)) }
                    SegmentKeys(options: Self.modes, selection: modeBinding(at: index))
                    IconKey(symbol: "minus", size: 24, kind: .quiet, help: "Entfernen") {
                        if index < items.count { items.remove(at: index) }
                    }
                }
            }
            HStack(spacing: 6) {
                Button("+ EINTRAG") { items.append(AppLaunch(name: "")) }
                    .buttonStyle(KeyStyle(kind: .normal, height: 24))
                Button("APP WÄHLEN …") {
                    items.append(contentsOf: Panels.pickApps().map { AppLaunch(name: $0) })
                }
                .buttonStyle(KeyStyle(kind: .normal, height: 24))
                RunningAppsMenu { items.append(AppLaunch(name: $0)) }
                Spacer()
                Engraved("Vollbild und Max brauchen Bedienungshilfen", size: 7.5, color: Theme.textFaint)
            }
        }
    }

    private func nameBinding(at index: Int) -> Binding<String> {
        Binding(
            get: { index < items.count ? items[index].name : "" },
            set: { if index < items.count { items[index].name = $0 } }
        )
    }

    private func modeBinding(at index: Int) -> Binding<WindowMode> {
        Binding(
            get: { index < items.count ? items[index].mode : .normal },
            set: { if index < items.count { items[index].mode = $0 } }
        )
    }
}

/// Menü mit den gerade laufenden Apps.
struct RunningAppsMenu: View {
    let onPick: (String) -> Void

    var body: some View {
        if Theme.snapshotMode {
            Button("LAUFENDE APPS ▾") {}
                .buttonStyle(KeyStyle(kind: .normal, height: 24))
        } else {
            Menu {
                ForEach(AppLocator.runningAppNames, id: \.self) { name in
                    Button(name) { onPick(name) }
                }
            } label: {
                Text("Laufende Apps")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }
}

struct StringListEditor: View {
    enum Kind { case app, file, none }

    var title: String? = nil
    @Binding var items: [String]
    let placeholder: String
    let kind: Kind

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title {
                Engraved(title, size: 8, color: Theme.textFaint)
            }
            ForEach(Array(items.indices), id: \.self) { index in
                HStack(spacing: 6) {
                    InsetField { PlainField(prompt: placeholder, text: binding(at: index)) }
                    IconKey(symbol: "minus", size: 24, kind: .quiet, help: "Entfernen") {
                        if index < items.count { items.remove(at: index) }
                    }
                }
            }
            HStack(spacing: 6) {
                Button("+ EINTRAG") { items.append("") }
                    .buttonStyle(KeyStyle(kind: .normal, height: 24))
                switch kind {
                case .app:
                    Button("APP WÄHLEN …") { items.append(contentsOf: Panels.pickApps()) }
                        .buttonStyle(KeyStyle(kind: .normal, height: 24))
                    RunningAppsMenu { items.append($0) }
                case .file:
                    Button("DATEI WÄHLEN …") { items.append(contentsOf: Panels.pickFiles()) }
                        .buttonStyle(KeyStyle(kind: .normal, height: 24))
                case .none:
                    EmptyView()
                }
            }
        }
    }

    private func binding(at index: Int) -> Binding<String> {
        Binding(
            get: { index < items.count ? items[index] : "" },
            set: { if index < items.count { items[index] = $0 } }
        )
    }
}
