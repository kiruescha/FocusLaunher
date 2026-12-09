import AppKit
import ApplicationServices
import ServiceManagement
import SwiftUI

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
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        supportFolder = base.appendingPathComponent("FokusLauncher", isDirectory: true)
        try? FileManager.default.createDirectory(at: supportFolder, withIntermediateDirectories: true)
        configURL = supportFolder.appendingPathComponent("config.json")

        var loaded = AppState.loadConfig(from: configURL)
        let needsMigration = loaded.configVersion < AppConfig.currentVersion
        loaded.migrate()
        config = loaded
        pomodoro = PomodoroTimer(settings: loaded.pomodoro)
        inbox = InboxStore(baseFolder: supportFolder)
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

        // Sichtbares Lebenszeichen: Es gibt kein Menüleisten-Symbol mehr, also kurz in der Notch melden.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            MainActor.assumeIsolated {
                NotchController.shared.showToast("Fokus-Launcher läuft – Maus an die Notch")
            }
        }
        // Beim ersten Start von Version 3 die Einstellungen zeigen, damit man sieht, dass die App läuft.
        let welcomeKey = "didShowWelcomeV3"
        if !UserDefaults.standard.bool(forKey: welcomeKey) {
            UserDefaults.standard.set(true, forKey: welcomeKey)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                MainActor.assumeIsolated { AppState.shared.showSettings() }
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
        // Berechtigung neu prüfen, wenn der Nutzer aus den Systemeinstellungen zurückkommt
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated {
                AppState.shared.refreshAccessibility()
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
        Task { @MainActor in
            let result = await runner.run(profile, pomodoro: pomodoro, inbox: inbox,
                                          forceQuitStuck: forceQuit,
                                          confirm: { names in await NotchController.shared.askToQuit(names) })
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
            NotchController.shared.showToast(problems.first ?? "\(profile.name) aktiv ✓")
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

    func showSettings() {
        WindowManager.shared.show(id: "settings", title: "Fokus-Launcher – Einstellungen",
                                  size: NSSize(width: 820, height: 640)) {
            SettingsView()
                .environmentObject(self)
        }
    }

    // MARK: Tastenkürzel

    private func hotKeysChanged(from old: AppConfig) -> Bool {
        old.profiles.map { [$0.id.uuidString, $0.hotKey.display, "\($0.hotKey.enabled)"] }
            != config.profiles.map { [$0.id.uuidString, $0.hotKey.display, "\($0.hotKey.enabled)"] }
            || old.pomodoroHotKey != config.pomodoroHotKey
            || old.inboxHotKey != config.inboxHotKey
            || old.quickNoteHotKey != config.quickNoteHotKey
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
        if !manager.register(HotKeySpec(enabled: true, key: "F"), action: { NotchController.shared.togglePanel() }) {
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

    private static func loadConfig(from url: URL) -> AppConfig {
        guard let data = try? Data(contentsOf: url) else { return .defaults }
        do {
            return try JSONDecoder().decode(AppConfig.self, from: data)
        } catch {
            // Kaputte Datei sichern statt überschreiben
            let backup = url.deletingLastPathComponent().appendingPathComponent("config-defekt.json")
            try? FileManager.default.removeItem(at: backup)
            try? FileManager.default.moveItem(at: url, to: backup)
            return .defaults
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
}
