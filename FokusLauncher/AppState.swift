import AppKit
import ApplicationServices
import ServiceManagement
import SwiftUI
import UserNotifications

/// Seiten des Einstellungsfensters
enum SettingsPage: Hashable {
    case check, timer, keys, inbox, system
    case profile(UUID)
}

/// Ein Punkt im Systemcheck
struct SystemCheck: Identifiable {
    enum Fix {
        case accessibility, notifications, launchAtLogin, keys, updates, profile(UUID), openApplicationsFolder
    }

    let id: String
    let title: String
    let detail: String
    let status: CheckStatus
    var fix: Fix? = nil
    var fixTitle: String = "Beheben"
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var config: AppConfig {
        didSet {
            guard config != oldValue else { return }
            save()
            pomodoro.settings = config.pomodoro
            WindowManager.shared.setFloating(id: "inbox", config.inboxFloating)
            if hotKeysChanged(from: oldValue) { registerHotKeys() }
        }
    }

    @Published var status = ""
    @Published var hotKeyProblems: [String] = []
    @Published var runningProfileID: UUID?
    @Published var activeProfileID: UUID?
    /// Apps, die sich beim letzten Profil-Start nicht beenden ließen
    @Published var leftoverApps: [String] = []
    /// Hat der Fokus-Launcher die Bedienungshilfen-Berechtigung (für Vollbild/Maximieren)?
    @Published private(set) var accessibilityGranted: Bool = AXIsProcessTrusted()
    /// Dürfen Mitteilungen gezeigt werden? (nil = noch unbekannt)
    @Published private(set) var notificationsAllowed: Bool?
    /// Welche Seite der Einstellungen offen ist
    @Published var settingsPage: SettingsPage = .check
    /// Hinweis, wenn die Einstellungsdatei kaputt war
    @Published private(set) var configWarning: String?

    let pomodoro: PomodoroTimer
    let inbox: InboxStore
    let runner = ProfileRunner()
    let supportFolder: URL
    private let configURL: URL
    private var leftoverRefs: [NSRunningApplication] = []
    private var didRequestAccessibility = false
    private var observers: [NSObjectProtocol] = []
    private var accessibilityPoll: Task<Void, Never>?

    private init() {
        supportFolder = Storage.folder
        configURL = supportFolder.appendingPathComponent("config.json")

        let (loadedConfig, warning) = AppState.loadConfig(from: configURL)
        var loaded = loadedConfig
        let needsMigration = loaded.configVersion < AppConfig.currentVersion
        loaded.migrate()
        config = loaded
        pomodoro = PomodoroTimer(settings: loaded.pomodoro, defaults: Storage.defaults)
        inbox = InboxStore(baseFolder: supportFolder)
        configWarning = warning
        if needsMigration { save() }
    }

    func start() {
        if !FileManager.default.fileExists(atPath: configURL.path) { save() }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        Log.write("════ Fokus-Launcher \(version) gestartet (\(Bundle.main.bundlePath)), Bedienungshilfen: \(AXIsProcessTrusted() ? "ja" : "nein")")
        registerHotKeys()
        Updater.shared.startSchedule()
        enableLaunchAtLoginOnFirstRun()
        observeSystem()
        refreshAccessibility()
        NotchController.shared.start(state: self)
        refreshNotificationStatus()

        // Sichtbares Lebenszeichen: Es gibt kein Menüleisten-Symbol, also kurz in der Notch melden.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            MainActor.assumeIsolated {
                let state = AppState.shared
                if let warning = state.configWarning {
                    NotchController.shared.showToast(warning, status: .warn)
                } else if let message = state.pomodoro.restoreMessage {
                    NotchController.shared.showToast(message, status: .ok)
                } else {
                    NotchController.shared.showToast("Fokus-Launcher \(Updater.currentVersion) bereit · Maus an die Notch")
                }
            }
        }
        // Beim ersten Start von Version 4 die Einstellungen (Systemcheck) zeigen.
        let welcomeKey = "didShowWelcomeV4"
        if !UserDefaults.standard.bool(forKey: welcomeKey) {
            UserDefaults.standard.set(true, forKey: welcomeKey)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                MainActor.assumeIsolated { AppState.shared.showSettings(page: .check) }
            }
        }
    }

    private func observeSystem() {
        guard observers.isEmpty else { return }
        // Apps, die sich später doch noch beenden (z.B. nach "Sichern"), aus der Liste nehmen
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { note in
            let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            MainActor.assumeIsolated {
                AppState.shared.appTerminated(pid: pid)
            }
        })
        // Berechtigungen neu prüfen, wenn der Nutzer aus den Systemeinstellungen zurückkommt
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                AppState.shared.refreshAccessibility()
                AppState.shared.refreshNotificationStatus()
            }
        })
        // Nach dem Aufwachen: Bildschirm und Tastenkürzel neu einrichten (macOS verliert sie manchmal)
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                Log.write("Aufgewacht: Insel und Tastenkürzel neu eingerichtet")
                NotchController.shared.updateFrame()
                AppState.shared.registerHotKeys()
            }
        })
    }

    private func appTerminated(pid: pid_t?) {
        guard !leftoverRefs.isEmpty else { return }
        leftoverRefs.removeAll { $0.isTerminated || $0.processIdentifier == pid }
        let names = leftoverRefs.map { ProfileRunner.displayName($0) }
        if names != leftoverApps { leftoverApps = names }
    }

    // MARK: Bedienungshilfen (für Vollbild / Maximieren)

    func refreshAccessibility() {
        let granted = AXIsProcessTrusted()
        if granted != accessibilityGranted { accessibilityGranted = granted }
    }

    /// Zeigt die macOS-Abfrage und öffnet Systemeinstellungen › Datenschutz & Sicherheit › Bedienungshilfen.
    func requestAccessibility() {
        didRequestAccessibility = true
        Log.write("Bedienungshilfen-Berechtigung angefragt")
        WindowArranger.promptForTrust()
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        // Ein paar Minuten lang nachsehen, ob die Berechtigung erteilt wurde
        accessibilityPoll?.cancel()
        accessibilityPoll = Task { @MainActor [weak self] in
            for _ in 0..<90 {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if Task.isCancelled { return }
                guard let self else { return }
                self.refreshAccessibility()
                if self.accessibilityGranted {
                    Log.write("Bedienungshilfen erlaubt ✓")
                    return
                }
            }
        }
    }

    /// Schaltet "Beim Anmelden starten" automatisch einmal ein, sobald die App im Programme-Ordner liegt.
    /// (Danach entscheidet nur noch der Schalter in den Einstellungen.)
    private func enableLaunchAtLoginOnFirstRun() {
        let key = "didAutoEnableLaunchAtLogin"
        let path = Bundle.main.bundlePath
        let inApplications = path.hasPrefix("/Applications/")
            || path.hasPrefix(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path + "/")
        guard inApplications, !UserDefaults.standard.bool(forKey: key) else { return }
        do {
            if SMAppService.mainApp.status != .enabled { try SMAppService.mainApp.register() }
            UserDefaults.standard.set(true, forKey: key)
            status = "Startet ab jetzt automatisch beim Anmelden ✓"
        } catch {
            status = "Autostart: \(error.localizedDescription)"
        }
    }

    // MARK: Profile

    func runProfile(id: UUID) {
        guard runningProfileID == nil,
              let profile = config.profiles.first(where: { $0.id == id }) else { return }
        runningProfileID = id
        status = "Starte \(profile.name) …"
        let forceQuit = config.forceQuitStuckApps
        let steps = ProfileRunner.steps
        let notch = NotchController.shared
        notch.setRunStatus(.init(profileName: profile.name, step: 0, total: steps.count, label: steps[0]))
        Task { @MainActor in
            let result = await runner.run(profile, pomodoro: pomodoro, inbox: inbox,
                                          forceQuitStuck: forceQuit,
                                          confirm: { names in await NotchController.shared.askToQuit(names) },
                                          progress: { step in
                                              let i = min(max(0, step), steps.count - 1)
                                              NotchController.shared.setRunStatus(
                                                  .init(profileName: profile.name, step: i, total: steps.count, label: steps[i]))
                                          })
            notch.setRunStatus(nil)
            runningProfileID = nil
            activeProfileID = id
            leftoverRefs = result.leftovers
            leftoverApps = result.leftovers.map { ProfileRunner.displayName($0) }

            if result.needsAccessibility, !didRequestAccessibility {
                requestAccessibility()
            }
            refreshAccessibility()

            let problems = result.problems
            status = problems.isEmpty
                ? "\(profile.name) ist aktiv ✓"
                : "\(profile.name) gestartet, aber:\n• " + problems.joined(separator: "\n• ")
            NotchController.shared.showToast(problems.first ?? "\(profile.name) aktiv",
                                             status: problems.isEmpty ? .ok : .warn)
        }
    }

    /// Beendet die hängengebliebenen Apps hart (ungesicherte Änderungen gehen verloren).
    func forceQuitLeftovers() {
        var targets = leftoverRefs.filter { !$0.isTerminated }
        if targets.isEmpty, !leftoverApps.isEmpty {
            // Zur Sicherheit über die Namen suchen
            targets = NSWorkspace.shared.runningApplications.filter { app in
                leftoverApps.contains { AppLocator.matches(app, $0) }
            }
        }
        for app in targets {
            let ok = app.forceTerminate()
            Log.write("Hart beenden (manuell): \(ProfileRunner.displayName(app)) → \(ok ? "ok" : "fehlgeschlagen")")
        }
        leftoverRefs = []
        leftoverApps = []
    }

    func addProfile() -> UUID {
        var profile = FocusProfile()
        profile.name = "Profil \(config.profiles.count + 1)"
        config.profiles.append(profile)
        return profile.id
    }

    func deleteProfile(id: UUID) {
        config.profiles.removeAll { $0.id == id }
    }

    func binding(forProfile id: UUID) -> Binding<FocusProfile> {
        Binding(
            get: { [weak self] in
                self?.config.profiles.first(where: { $0.id == id }) ?? FocusProfile()
            },
            set: { [weak self] newValue in
                guard let self, let i = self.config.profiles.firstIndex(where: { $0.id == id }) else { return }
                self.config.profiles[i] = newValue
            }
        )
    }

    // MARK: Fenster

    func showInbox() {
        WindowManager.shared.show(id: "inbox", title: "Inbox", size: NSSize(width: 440, height: 560),
                                  floating: config.inboxFloating) {
            InboxView()
                .environmentObject(self)
                .environmentObject(self.inbox)
        }
    }

    func showSettings(page: SettingsPage? = nil) {
        if let page { settingsPage = page }
        WindowManager.shared.show(id: "settings", title: "Fokus-Launcher – Einstellungen",
                                  size: NSSize(width: 860, height: 640)) {
            SettingsView()
                .environmentObject(self)
        }
    }

    // MARK: Tastenkürzel

    private func hotKeysChanged(from old: AppConfig) -> Bool {
        old.profiles.map(\.id) != config.profiles.map(\.id)
            || old.profiles.map(\.hotKey) != config.profiles.map(\.hotKey)
            || old.pomodoroHotKey != config.pomodoroHotKey
            || old.inboxHotKey != config.inboxHotKey
            || old.quickNoteHotKey != config.quickNoteHotKey
    }

    /// Notch-Panel auf-/zuklappen: immer ⌃⌥⌘F (Rückfall, falls die Maus die Notch nicht trifft)
    static let panelHotKey = HotKeySpec(enabled: true, key: "F")

    /// Alle eigenen Kürzel mit Namen (für Doppelt-Prüfung und Anzeige).
    var allHotKeys: [(name: String, spec: HotKeySpec)] {
        var list: [(name: String, spec: HotKeySpec)] = config.profiles.map { (name: $0.name, spec: $0.hotKey) }
        list.append((name: "Pomodoro", spec: config.pomodoroHotKey))
        list.append((name: "Inbox", spec: config.inboxHotKey))
        list.append((name: "Schnelle Notiz", spec: config.quickNoteHotKey))
        list.append((name: "Notch-Panel", spec: AppState.panelHotKey))
        return list.filter { $0.spec.enabled }
    }

    /// Name eines anderen eigenen Kürzels mit derselben Kombination (oder nil).
    func duplicateName(for spec: HotKeySpec, excluding name: String) -> String? {
        guard spec.enabled else { return nil }
        return allHotKeys.first { $0.name != name && $0.spec.sameCombination(as: spec) }?.name
    }

    func registerHotKeys() {
        let manager = HotKeyManager.shared
        manager.unregisterAll()
        var problems: [String] = []

        for profile in config.profiles where profile.hotKey.enabled {
            let id = profile.id
            if !manager.register(profile.hotKey, action: { [weak self] in self?.runProfile(id: id) }) {
                problems.append("\(profile.name) (\(profile.hotKey.display))")
            }
        }
        if config.pomodoroHotKey.enabled,
           !manager.register(config.pomodoroHotKey, action: { [weak self] in self?.pomodoro.toggle() }) {
            problems.append("Pomodoro (\(config.pomodoroHotKey.display))")
        }
        // Notch-Panel auf-/zuklappen: ⌃⌥⌘F (fest, als Rückfall, falls man die Notch mit der Maus nicht trifft)
        if !manager.register(AppState.panelHotKey, action: { NotchController.shared.togglePanel() }) {
            problems.append("Notch-Panel (⌃⌥⌘F)")
        }
        if config.inboxHotKey.enabled,
           !manager.register(config.inboxHotKey, action: { [weak self] in self?.showInbox() }) {
            problems.append("Inbox (\(config.inboxHotKey.display))")
        }
        if config.quickNoteHotKey.enabled,
           !manager.register(config.quickNoteHotKey, action: { NotchController.shared.showQuickNote() }) {
            problems.append("Schnelle Notiz (\(config.quickNoteHotKey.display))")
        }
        if !problems.isEmpty { Log.write("Tastenkürzel belegt: " + problems.joined(separator: ", ")) }
        hotKeyProblems = problems
    }

    // MARK: Bei Anmeldung starten

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
                status = "Autostart: \(error.localizedDescription)"
            }
        }
    }

    // MARK: Speichern / Laden

    private static func loadConfig(from url: URL) -> (AppConfig, String?) {
        guard let data = try? Data(contentsOf: url) else { return (.defaults, nil) }
        do {
            return (try JSONDecoder().decode(AppConfig.self, from: data), nil)
        } catch {
            // Kaputte Datei sichern statt überschreiben
            let stamp = Int(Date().timeIntervalSince1970)
            let backup = url.deletingLastPathComponent().appendingPathComponent("config-defekt-\(stamp).json")
            try? FileManager.default.moveItem(at: url, to: backup)
            Log.write("Einstellungen nicht lesbar, gesichert als \(backup.lastPathComponent): \(error)")
            return (.defaults, "Einstellungen waren beschädigt · Standard geladen, Kopie gesichert")
        }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(config) {
            try? data.write(to: configURL, options: .atomic)
        }
    }

    func revealConfigFolder() {
        NSWorkspace.shared.open(supportFolder)
    }

    /// Öffnet das Protokoll (log.txt) – hilfreich, wenn etwas nicht klappt.
    func openLog() {
        if !FileManager.default.fileExists(atPath: Log.fileURL.path) {
            FileManager.default.createFile(atPath: Log.fileURL.path, contents: Data())
        }
        NSWorkspace.shared.open(Log.fileURL)
    }

    // MARK: Fächer

    /// Fügt ein Fach (z.B. "Mathe") hinzu, falls es noch nicht existiert (Groß-/Kleinschreibung egal).
    func addSubjectIfNeeded(_ name: String) {
        let subject = name.trimmed
        guard !subject.isEmpty,
              !config.subjects.contains(where: { $0.caseInsensitiveCompare(subject) == .orderedSame }) else { return }
        config.subjects.append(subject)
    }

    // MARK: Systemcheck

    func refreshNotificationStatus() {
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            let allowed = settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional
            Task { @MainActor in
                if AppState.shared.notificationsAllowed != allowed { AppState.shared.notificationsAllowed = allowed }
            }
        }
    }

    /// Nur für die Vorschaubilder im Build
    var previewChecks: [SystemCheck]?

    /// Alle Prüfpunkte des Systemchecks.
    var systemChecks: [SystemCheck] {
        if let previewChecks { return previewChecks }
        var list: [SystemCheck] = []
        let notch = NotchController.shared
        list.append(notch.hasNotch
            ? SystemCheck(id: "notch", title: "Notch", detail: "Erkannt auf \(notch.screenName)", status: .ok)
            : SystemCheck(id: "notch", title: "Notch",
                          detail: "Keine Notch gefunden · die Insel sitzt oben in der Mitte der Menüleiste", status: .warn))

        list.append(accessibilityGranted
            ? SystemCheck(id: "ax", title: "Bedienungshilfen", detail: "Erlaubt · Vollbild und Maximieren funktionieren", status: .ok)
            : SystemCheck(id: "ax", title: "Bedienungshilfen",
                          detail: "Fehlt · ohne dieses Recht öffnen Apps nicht im Vollbild", status: .error,
                          fix: .accessibility, fixTitle: "Erlauben"))

        if hotKeyProblems.isEmpty {
            list.append(SystemCheck(id: "keys", title: "Tastenkürzel", detail: "\(allHotKeys.count) aktiv, keine Konflikte", status: .ok))
        } else {
            list.append(SystemCheck(id: "keys", title: "Tastenkürzel",
                                    detail: "Belegt: " + hotKeyProblems.joined(separator: ", "), status: .warn,
                                    fix: .keys, fixTitle: "Ändern"))
        }

        // Apps, die Profile öffnen sollen
        for profile in config.profiles {
            let missing = profile.appsToOpen.map(\.name).filter { !$0.isBlank && AppLocator.find($0) == nil }
            if !missing.isEmpty {
                list.append(SystemCheck(id: "apps-\(profile.id)", title: "Profil \(profile.name)",
                                        detail: "Nicht gefunden: " + missing.joined(separator: ", "), status: .warn,
                                        fix: .profile(profile.id), fixTitle: "Profil öffnen"))
            }
        }

        switch notificationsAllowed {
        case .some(true):
            list.append(SystemCheck(id: "notify", title: "Mitteilungen", detail: "Erlaubt · Hinweis am Ende jeder Phase", status: .ok))
        case .some(false):
            list.append(SystemCheck(id: "notify", title: "Mitteilungen",
                                    detail: "Aus · du bekommst am Phasenende nur den Ton", status: .warn,
                                    fix: .notifications, fixTitle: "Einstellungen"))
        case .none:
            break
        }

        if Updater.canInstall {
            list.append(launchAtLogin
                ? SystemCheck(id: "login", title: "Autostart", detail: "Startet beim Anmelden", status: .ok)
                : SystemCheck(id: "login", title: "Autostart", detail: "Aus · nach einem Neustart musst du die App selbst öffnen",
                              status: .warn, fix: .launchAtLogin, fixTitle: "Einschalten"))
        } else {
            list.append(SystemCheck(id: "folder", title: "Programme-Ordner",
                                    detail: "Die App läuft nicht aus „Programme“ · Autostart und Updates sind aus",
                                    status: .warn, fix: .openApplicationsFolder, fixTitle: "Ordner zeigen"))
        }

        switch Updater.shared.phase {
        case .failed(let text):
            list.append(SystemCheck(id: "update", title: "Updates", detail: text, status: .warn, fix: .updates, fixTitle: "Erneut prüfen"))
        case .available(let v):
            list.append(SystemCheck(id: "update", title: "Updates", detail: "Version \(v) verfügbar", status: .warn,
                                    fix: .updates, fixTitle: "Installieren"))
        default:
            list.append(SystemCheck(id: "update", title: "Updates", detail: "Version \(Updater.currentVersion) · aktuell", status: .ok))
        }
        return list
    }

    /// Zahl der Hinweise (gelb/rot) für das Typenschild der Insel.
    var checkIssues: [SystemCheck] { systemChecks.filter { $0.status != .ok } }

    func perform(_ fix: SystemCheck.Fix) {
        switch fix {
        case .accessibility:
            requestAccessibility()
        case .notifications:
            Notifier.requestPermission()
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.notifications") {
                NSWorkspace.shared.open(url)
            }
        case .launchAtLogin:
            launchAtLogin = true
        case .keys:
            showSettings(page: .keys)
        case .updates:
            if case .available = Updater.shared.phase { Updater.shared.install() } else { Updater.shared.check(userInitiated: true) }
        case .profile(let id):
            showSettings(page: .profile(id))
        case .openApplicationsFolder:
            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
        }
    }
}
