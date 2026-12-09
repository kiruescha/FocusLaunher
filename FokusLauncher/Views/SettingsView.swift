import AppKit
import Combine
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var state: AppState
    @State private var selection: SidebarItem? = .general

    enum SidebarItem: Hashable {
        case general
        case profile(UUID)
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selection) {
                Section("App") {
                    Label("Allgemein & Pomodoro", systemImage: "gearshape")
                        .tag(SidebarItem.general)
                }
                Section("Profile") {
                    ForEach(state.config.profiles) { profile in
                        Label(profile.name, systemImage: profile.symbol)
                            .tag(SidebarItem.profile(profile.id))
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button {
                        selection = .profile(state.addProfile())
                    } label: {
                        Label("Profil hinzufügen", systemImage: "plus")
                    }
                    Spacer()
                }
                .buttonStyle(.borderless)
                .padding(10)
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
        } detail: {
            switch selection {
            case .profile(let id) where state.config.profiles.contains(where: { $0.id == id }):
                ProfileEditor(profile: state.binding(forProfile: id)) {
                    state.deleteProfile(id: id)
                    selection = .general
                }
                .id(id)
            default:
                GeneralSettingsView()
            }
        }
        .frame(minWidth: 720, minHeight: 520)
    }
}

// MARK: - Allgemein

struct GeneralSettingsView: View {
    @EnvironmentObject private var state: AppState
    private let permissionTimer = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    private var presetBinding: Binding<PomodoroPreset> {
        Binding(
            get: { state.config.pomodoro.preset },
            set: { preset in
                if preset != .custom { state.config.pomodoro.apply(preset) }
            }
        )
    }

    private var roundsTitle: String {
        let n = state.config.pomodoro.totalRounds
        return n == 0 ? "Runden gesamt: endlos" : "Runden gesamt: \(n)"
    }

    private var accessibilityText: String {
        state.accessibilityGranted
            ? "Erlaubt ✓"
            : "Nötig, damit Apps im Vollbild bzw. maximiert öffnen und erkannt wird, welche Apps offene Fenster haben."
    }

    var body: some View {
        Form {
            Section {
                Picker("Vorlage", selection: presetBinding) {
                    ForEach(PomodoroPreset.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.segmented)
                Stepper("Fokus: \(state.config.pomodoro.focusMinutes) Min.",
                        value: $state.config.pomodoro.focusMinutes, in: 5...180, step: 5)
                Stepper("Kurze Pause: \(state.config.pomodoro.shortBreakMinutes) Min.",
                        value: $state.config.pomodoro.shortBreakMinutes, in: 1...30)
                Stepper("Lange Pause: \(state.config.pomodoro.longBreakMinutes) Min.",
                        value: $state.config.pomodoro.longBreakMinutes, in: 5...60, step: 5)
                Stepper("Lange Pause nach \(state.config.pomodoro.sessionsUntilLongBreak) Runden",
                        value: $state.config.pomodoro.sessionsUntilLongBreak, in: 2...8)
                Stepper(roundsTitle, value: $state.config.pomodoro.totalRounds, in: 0...12)
                Toggle("Pausen automatisch starten", isOn: $state.config.pomodoro.autoStartBreaks)
                Toggle("Nächste Fokus-Runde automatisch starten", isOn: $state.config.pomodoro.autoStartFocus)
                Toggle("Dezenter Ton am Ende einer Phase", isOn: $state.config.pomodoro.playSound)
            } header: {
                Text("Pomodoro")
            } footer: {
                Text("Vorlage wählen oder unten eigene Werte einstellen. „Runden gesamt“ = nach so vielen Fokus-Runden ist Schluss (0 = endlos).")
            }

            Section("Tastenkürzel") {
                HotKeyEditor(title: "Pomodoro Start/Pause", spec: $state.config.pomodoroHotKey)
                HotKeyEditor(title: "Inbox öffnen", spec: $state.config.inboxHotKey)
                HotKeyEditor(title: "Schnelle Notiz (öffnet ein Textfeld in der Notch)", spec: $state.config.quickNoteHotKey)
                if !state.hotKeyProblems.isEmpty {
                    Text("Diese Kürzel sind schon von einer anderen App belegt: \(state.hotKeyProblems.joined(separator: ", "))")
                        .foregroundStyle(.orange)
                }
            }

            Section {
                StringListEditor(title: "Fächer", items: $state.config.subjects,
                                 placeholder: "z.B. Mathe", kind: .none)
            } header: {
                Text("Inbox")
            } footer: {
                Text("Tipp: Schreib „#Mathe“ in eine Notiz – sie wird dann automatisch dem Fach zugeordnet (neue Fächer werden hier ergänzt).")
            }

            Section {
                Toggle("Hängende Apps nach ein paar Sekunden erzwingen (ungespeicherte Änderungen gehen verloren)",
                       isOn: $state.config.forceQuitStuckApps)
            } header: {
                Text("Apps schließen")
            } footer: {
                Text("Ohne diese Option fragen Apps mit ungespeicherten Änderungen selbst nach. Was dann noch offen ist, zeigt die Notch unter „Noch offen“ mit einem Knopf zum Erzwingen.")
            }

            Section("Berechtigungen") {
                HStack(alignment: .top) {
                    Image(systemName: state.accessibilityGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(state.accessibilityGranted ? Color.green : Color.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Bedienungshilfen")
                            .font(.body.weight(.medium))
                        Text(accessibilityText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    if !state.accessibilityGranted {
                        Button("Erlauben …") { state.requestAccessibility() }
                    }
                }
                PermissionLine(symbol: "gearshape.2", title: "Automation",
                               text: "Beim ersten Mal fragt macOS, ob der Fokus-Launcher Spotify (Playlist abspielen/pausieren) und Finder (Fenster schließen) steuern darf – bitte „OK“ klicken.",
                               buttonTitle: "Einstellungen öffnen",
                               url: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")
                PermissionLine(symbol: "bell.badge", title: "Mitteilungen",
                               text: "Für die Meldung am Ende einer Pomodoro-Phase.",
                               buttonTitle: "Einstellungen öffnen",
                               url: "x-apple.systempreferences:com.apple.preference.notifications")
                Text("Falls nach dem Aktualisieren etwas nicht mehr klappt: In Systemeinstellungen → Datenschutz & Sicherheit → Bedienungshilfen den alten Eintrag „FokusLauncher“ mit − entfernen und neu erlauben.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            UpdateSection()

            Section("System") {
                Toggle("Beim Anmelden automatisch starten", isOn: $state.launchAtLogin)
                HStack {
                    Button("Einstellungs-Ordner im Finder zeigen") { state.revealConfigFolder() }
                    Button("Protokoll öffnen") { state.openLog() }
                    Spacer()
                    Button("Fokus-Launcher beenden") { NSApp.terminate(nil) }
                }
                Text("Der Fokus-Launcher läuft unsichtbar im Hintergrund – fahr mit der Maus an die Kamera-Notch, um ihn zu öffnen.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Allgemein")
        .onAppear { state.refreshAccessibility() }
        .onReceive(permissionTimer) { _ in
            if !state.accessibilityGranted { state.refreshAccessibility() }
        }
    }
}

struct PermissionLine: View {
    let symbol: String
    let title: String
    let text: String
    let buttonTitle: String
    let url: String

    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(text)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Button(buttonTitle) {
                if let link = URL(string: url) { NSWorkspace.shared.open(link) }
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
        Form {
            Section("Profil") {
                TextField("Name", text: $profile.name)
                Picker("Symbol", selection: $profile.symbol) {
                    ForEach(FocusProfile.symbols, id: \.self) { symbol in
                        Label(symbol, systemImage: symbol).labelStyle(.iconOnly).tag(symbol)
                    }
                }
                HotKeyEditor(title: "Tastenkürzel", spec: $profile.hotKey)
            }

            Section {
                Picker("Beim Start", selection: $profile.quitMode) {
                    ForEach(QuitMode.allCases) { Text($0.label).tag($0) }
                }
                switch profile.quitMode {
                case .none:
                    EmptyView()
                case .listed:
                    StringListEditor(title: "Diese Apps beenden", items: $profile.appsToQuit,
                                     placeholder: "App-Name, z.B. Discord", kind: .app)
                case .allExceptKeep:
                    StringListEditor(title: "Ausnahmen – diese Apps nie schließen",
                                     items: $profile.appsToKeep, placeholder: "App-Name, z.B. Xcode", kind: .app)
                }
                if profile.quitMode == .allExceptKeep {
                    Toggle("Nur Apps mit offenem Fenster schließen", isOn: $profile.onlyWindowedApps)
                }
                if profile.quitMode != .none {
                    Toggle("Vorher kurz nachfragen (Ja/Nein)", isOn: $profile.confirmBeforeQuit)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Würde gerade beendet werden:").font(.caption.weight(.semibold))
                            Spacer()
                            Button("Aktualisieren") { previewTick += 1 }.controlSize(.small)
                        }
                        Text(quitPreview.isEmpty ? "– nichts –" : quitPreview.joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Toggle("Alle Finder-Fenster schließen", isOn: $profile.closeFinderWindows)
            } header: {
                Text("Aufräumen")
            } footer: {
                Text("Apps aus „Öffnen“ und der Fokus-Launcher selbst werden nie beendet. Apps mit ungespeicherten Änderungen fragen vorher selbst nach.")
            }

            Section {
                AppLaunchListEditor(items: $profile.appsToOpen)
                Toggle("Später-lesen-Einträge aus der Inbox öffnen", isOn: $profile.openReadLater)
                StringListEditor(title: "Dateien & Ordner (z.B. Vorlesungsskript als PDF)",
                                 items: $profile.filesToOpen, placeholder: "~/Documents/Uni/Skript.pdf", kind: .file)
                StringListEditor(title: "Webseiten / Tabs", items: $profile.urlsToOpen,
                                 placeholder: "https://moodle.meine-uni.de", kind: .none)
                HStack {
                    TextField("Browser für die Tabs", text: $profile.browser,
                              prompt: Text("leer = Standard-Browser"))
                    Button("Auswählen …") {
                        if let app = Panels.pickApps().first { profile.browser = app }
                    }
                }
            } header: {
                Text("Öffnen")
            } footer: {
                Text("„Vollbild“ und „Maximiert“ brauchen die Berechtigung „Bedienungshilfen“ (siehe Allgemein → Berechtigungen). „Im Hintergrund“ startet die App, ohne dass ein Fenster nach vorne kommt – ideal für Spotify.")
            }

            Section {
                Picker("Spotify", selection: $profile.spotifyAction) {
                    ForEach(SpotifyAction.allCases) { Text($0.label).tag($0) }
                }
                if profile.spotifyAction == .play {
                    TextField("Playlist-Link", text: $profile.spotifyPlaylist,
                              prompt: Text("https://open.spotify.com/playlist/…"))
                    if !profile.spotifyPlaylist.isBlank, Spotify.uri(from: profile.spotifyPlaylist) == nil {
                        Text("Link nicht erkannt").foregroundStyle(.orange).font(.caption)
                    }
                }
            } header: {
                Text("Musik")
            } footer: {
                Text("In Spotify: Playlist → ••• → Teilen → Link zur Playlist kopieren, dann hier einfügen.")
            }

            Section {
                TextField("Kurzbefehl ausführen", text: $profile.shortcutName,
                          prompt: Text("Name eines Kurzbefehls, z.B. Uni-Fokus an"))
                Toggle("Pomodoro neu starten", isOn: $profile.startPomodoro)
                Toggle("Pomodoro stoppen", isOn: $profile.stopPomodoro)
            } header: {
                Text("Extras")
            } footer: {
                Text("Tipp: Leg in der Kurzbefehle-App einen Kurzbefehl mit der Aktion „Fokus festlegen“ an. So schaltet das Profil auch „Nicht stören“ ein.")
            }

            Section {
                HStack {
                    Button {
                        state.runProfile(id: profile.id)
                    } label: {
                        Label("Profil jetzt ausführen", systemImage: "play.fill")
                    }
                    Spacer()
                    Button("Profil löschen", role: .destructive) { confirmDelete = true }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(profile.name)
        .confirmationDialog("„\(profile.name)“ wirklich löschen?", isPresented: $confirmDelete) {
            Button("Löschen", role: .destructive, action: onDelete)
        }
    }
}

// MARK: - Bausteine

/// Liste der Apps, die ein Profil öffnet – jeweils mit Fenster-Modus (Normal, Maximiert, Vollbild, Hintergrund).
struct AppLaunchListEditor: View {
    @Binding var items: [AppLaunch]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Apps öffnen").font(.subheadline.weight(.semibold))
            ForEach(Array(items.indices), id: \.self) { index in
                HStack {
                    TextField("", text: nameBinding(at: index), prompt: Text("App-Name, z.B. Goodnotes"))
                        .textFieldStyle(.roundedBorder)
                    Picker("", selection: modeBinding(at: index)) {
                        ForEach(WindowMode.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 150)
                    Button {
                        if index < items.count { items.remove(at: index) }
                    } label: {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                    }
                    .buttonStyle(.borderless)
                }
            }
            HStack(spacing: 12) {
                Button {
                    items.append(AppLaunch(name: ""))
                } label: {
                    Label("Eintrag", systemImage: "plus")
                }
                Button("App auswählen …") {
                    items.append(contentsOf: Panels.pickApps().map { AppLaunch(name: $0) })
                }
                Menu("Laufende Apps") {
                    ForEach(AppLocator.runningAppNames, id: \.self) { name in
                        Button(name) { items.append(AppLaunch(name: name)) }
                    }
                }
                .fixedSize()
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
        }
        .padding(.vertical, 2)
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

struct HotKeyEditor: View {
    let title: String
    @Binding var spec: HotKeySpec

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(title, isOn: $spec.enabled)
            if spec.enabled {
                HStack(spacing: 6) {
                    Toggle("⌃", isOn: $spec.control).help("Control")
                    Toggle("⌥", isOn: $spec.option).help("Option (Alt)")
                    Toggle("⇧", isOn: $spec.shift).help("Shift")
                    Toggle("⌘", isOn: $spec.command).help("Command")
                    Text("+")
                    Picker("", selection: $spec.key) {
                        ForEach(HotKeySpec.availableKeys, id: \.self) { Text($0).tag($0) }
                    }
                    .labelsHidden()
                    .frame(width: 70)
                    Spacer()
                    Text(spec.display).font(.body.monospaced()).foregroundStyle(.secondary)
                }
                .toggleStyle(.button)
                if !spec.hasModifier {
                    Text("Bitte mindestens eine Taste wie ⌘ oder ⌥ auswählen.")
                        .font(.caption).foregroundStyle(.orange)
                }
            }
        }
    }
}

struct StringListEditor: View {
    enum Kind { case app, file, none }

    let title: String
    @Binding var items: [String]
    let placeholder: String
    let kind: Kind

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline.weight(.semibold))
            ForEach(Array(items.indices), id: \.self) { index in
                HStack {
                    TextField("", text: binding(at: index), prompt: Text(placeholder))
                        .textFieldStyle(.roundedBorder)
                    Button {
                        if index < items.count { items.remove(at: index) }
                    } label: {
                        Image(systemName: "minus.circle.fill").foregroundStyle(.red)
                    }
                    .buttonStyle(.borderless)
                }
            }
            HStack(spacing: 12) {
                Button {
                    items.append("")
                } label: {
                    Label("Eintrag", systemImage: "plus")
                }
                switch kind {
                case .app:
                    Button("App auswählen …") { items.append(contentsOf: Panels.pickApps()) }
                    Menu("Laufende Apps") {
                        ForEach(AppLocator.runningAppNames, id: \.self) { name in
                            Button(name) { items.append(name) }
                        }
                    }
                    .fixedSize()
                case .file:
                    Button("Datei auswählen …") { items.append(contentsOf: Panels.pickFiles()) }
                case .none:
                    EmptyView()
                }
            }
            .buttonStyle(.borderless)
            .controlSize(.small)
        }
        .padding(.vertical, 2)
    }

    private func binding(at index: Int) -> Binding<String> {
        Binding(
            get: { index < items.count ? items[index] : "" },
            set: { if index < items.count { items[index] = $0 } }
        )
    }
}

// MARK: - Updates

struct UpdateSection: View {
    @EnvironmentObject private var state: AppState
    @ObservedObject private var updater = Updater.shared

    private var statusText: String {
        switch updater.phase {
        case .idle: return "Noch nicht geprüft"
        case .checking: return "Prüfe …"
        case .upToDate: return "Aktuell ✓"
        case .available(let v): return "Version \(v) verfügbar"
        case .installing(let v): return "Installiere \(v) …"
        case .failed(let text): return "Fehler: \(text)"
        }
    }

    private var updateAvailable: Bool {
        if case .available = updater.phase { return true }
        return false
    }

    var body: some View {
        Section {
            LabeledContent("Installierte Version", value: Updater.currentVersion)
            LabeledContent("Status", value: statusText)
            Toggle("Updates automatisch installieren", isOn: $state.config.autoUpdate)
            HStack {
                Button("Jetzt nach Updates suchen") { updater.check(userInitiated: true) }
                if updateAvailable {
                    Button("Jetzt aktualisieren") { updater.install() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!Updater.canInstall)
                }
            }
            TextField("Update-Quelle (GitHub besitzer/repo)", text: $state.config.updateRepo)
            if !Updater.canInstall {
                Text("Automatische Updates funktionieren nur, wenn die App im Programme-Ordner liegt (nicht beim Start aus Xcode).")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        } header: {
            Text("Updates")
        } footer: {
            Text("Die App holt neue Versionen kostenlos von GitHub, prüft die Prüfsumme und startet sich danach neu. Während ein Pomodoro läuft, wird nicht automatisch aktualisiert.")
        }
    }
}
