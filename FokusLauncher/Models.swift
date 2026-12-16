import Foundation
import Carbon.HIToolbox

// MARK: - Tastenkürzel

struct HotKeySpec: Codable, Equatable, Hashable {
    var enabled: Bool = true
    /// Beschriftung der Taste, wie sie auf der Tastatur steht (z.B. "U", "Z", "F5")
    var key: String = "U"
    var control: Bool = true
    var option: Bool = true
    var command: Bool = true
    var shift: Bool = false
    /// Virtueller Tastencode aus der Aufnahme (ab Version 4). Fehlt er (alte Einstellungen),
    /// wird die Taste mit der Beschriftung `key` im aktuellen Tastaturlayout gesucht.
    var keyCode: Int? = nil

    var display: String {
        var s = ""
        if control { s += "⌃" }
        if option { s += "⌥" }
        if shift { s += "⇧" }
        if command { s += "⌘" }
        return s + key.uppercased()
    }

    var hasModifier: Bool { control || option || command || shift }

    /// Der Code, der bei Carbon registriert wird.
    @MainActor
    var effectiveKeyCode: UInt32? {
        if let keyCode, keyCode >= 0 { return UInt32(keyCode) }
        if let code = KeyLayout.keyCode(for: key) { return UInt32(code) }
        guard let code = HotKeySpec.keyCodes[key.uppercased()] else { return nil }
        return UInt32(code)
    }

    var carbonModifiers: UInt32 {
        var m: UInt32 = 0
        if control { m |= UInt32(controlKey) }
        if option { m |= UInt32(optionKey) }
        if command { m |= UInt32(cmdKey) }
        if shift { m |= UInt32(shiftKey) }
        return m
    }

    /// Gleiche Tastenkombination (unabhängig davon, ob an/aus)?
    func sameCombination(as other: HotKeySpec) -> Bool {
        control == other.control && option == other.option && command == other.command && shift == other.shift
            && key.uppercased() == other.key.uppercased()
    }

    // Rückfall: Tastenpositionen im US-Layout (nur, falls das Layout nicht gelesen werden kann).
    static let keyCodes: [String: Int] = [
        "A": kVK_ANSI_A, "B": kVK_ANSI_B, "C": kVK_ANSI_C, "D": kVK_ANSI_D,
        "E": kVK_ANSI_E, "F": kVK_ANSI_F, "G": kVK_ANSI_G, "H": kVK_ANSI_H,
        "I": kVK_ANSI_I, "J": kVK_ANSI_J, "K": kVK_ANSI_K, "L": kVK_ANSI_L,
        "M": kVK_ANSI_M, "N": kVK_ANSI_N, "O": kVK_ANSI_O, "P": kVK_ANSI_P,
        "Q": kVK_ANSI_Q, "R": kVK_ANSI_R, "S": kVK_ANSI_S, "T": kVK_ANSI_T,
        "U": kVK_ANSI_U, "V": kVK_ANSI_V, "W": kVK_ANSI_W, "X": kVK_ANSI_X,
        "Y": kVK_ANSI_Y, "Z": kVK_ANSI_Z,
        "0": kVK_ANSI_0, "1": kVK_ANSI_1, "2": kVK_ANSI_2, "3": kVK_ANSI_3,
        "4": kVK_ANSI_4, "5": kVK_ANSI_5, "6": kVK_ANSI_6, "7": kVK_ANSI_7,
        "8": kVK_ANSI_8, "9": kVK_ANSI_9,
    ]
}

// MARK: - Profile

enum QuitMode: String, Codable, CaseIterable, Identifiable {
    case none
    case listed
    case allExceptKeep

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "Nichts beenden"
        case .listed: return "Nur bestimmte Apps beenden"
        case .allExceptKeep: return "Alles beenden außer …"
        }
    }
}

enum SpotifyAction: String, Codable, CaseIterable, Identifiable {
    case none
    case play
    case pause

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "Nichts tun"
        case .play: return "Playlist abspielen"
        case .pause: return "Musik pausieren"
        }
    }
}

/// Wie eine App beim Profil-Start geöffnet wird.
enum WindowMode: String, Codable, CaseIterable, Identifiable {
    case normal, maximized, fullscreen, background

    var id: String { rawValue }

    var label: String {
        switch self {
        case .normal: return "Normal"
        case .maximized: return "Maximiert"
        case .fullscreen: return "Vollbild"
        case .background: return "Im Hintergrund"
        }
    }
}

struct AppLaunch: Codable, Equatable, Hashable {
    var name: String
    var mode: WindowMode = .normal
}

struct FocusProfile: Identifiable, Equatable {
    var id = UUID()
    var name: String = "Neues Profil"
    var symbol: String = "star.fill"
    var hotKey = HotKeySpec(enabled: false, key: "1")

    var quitMode: QuitMode = .none
    var confirmBeforeQuit = true
    var onlyWindowedApps = true
    var appsToQuit: [String] = []
    var appsToKeep: [String] = []
    var closeFinderWindows = false

    var appsToOpen: [AppLaunch] = []
    /// Inbox-Einträge mit "Später lesen" beim Start öffnen
    var openReadLater = false
    var filesToOpen: [String] = []
    var urlsToOpen: [String] = []
    var browser: String = ""

    var spotifyAction: SpotifyAction = .none
    var spotifyPlaylist: String = ""

    var shortcutName: String = ""
    var startPomodoro = false
    var stopPomodoro = false

    static let symbols = [
        "graduationcap.fill", "house.fill", "book.fill", "brain.head.profile",
        "laptopcomputer", "briefcase.fill", "music.note", "moon.fill",
        "gamecontroller.fill", "figure.run", "pencil.and.outline", "star.fill",
    ]
}

extension FocusProfile: Codable {
    enum CodingKeys: String, CodingKey {
        case id, name, symbol, hotKey, quitMode, confirmBeforeQuit, onlyWindowedApps, appsToQuit, appsToKeep, closeFinderWindows,
             appsToOpen, openReadLater, filesToOpen, urlsToOpen, browser, spotifyAction, spotifyPlaylist,
             shortcutName, startPomodoro, stopPomodoro
    }

    // Tolerant: fehlende Felder (z.B. aus älteren Versionen) bekommen Standardwerte.
    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? id
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? name
        symbol = try c.decodeIfPresent(String.self, forKey: .symbol) ?? symbol
        hotKey = try c.decodeIfPresent(HotKeySpec.self, forKey: .hotKey) ?? hotKey
        quitMode = try c.decodeIfPresent(QuitMode.self, forKey: .quitMode) ?? quitMode
        confirmBeforeQuit = try c.decodeIfPresent(Bool.self, forKey: .confirmBeforeQuit) ?? confirmBeforeQuit
        onlyWindowedApps = try c.decodeIfPresent(Bool.self, forKey: .onlyWindowedApps) ?? onlyWindowedApps
        appsToQuit = try c.decodeIfPresent([String].self, forKey: .appsToQuit) ?? appsToQuit
        appsToKeep = try c.decodeIfPresent([String].self, forKey: .appsToKeep) ?? appsToKeep
        closeFinderWindows = try c.decodeIfPresent(Bool.self, forKey: .closeFinderWindows) ?? closeFinderWindows
        if let launches = try? c.decodeIfPresent([AppLaunch].self, forKey: .appsToOpen) {
            appsToOpen = launches
        } else if let names = try? c.decodeIfPresent([String].self, forKey: .appsToOpen) {
            appsToOpen = names.map { AppLaunch(name: $0) } // altes Format (nur Namen)
        }
        openReadLater = try c.decodeIfPresent(Bool.self, forKey: .openReadLater) ?? openReadLater
        filesToOpen = try c.decodeIfPresent([String].self, forKey: .filesToOpen) ?? filesToOpen
        urlsToOpen = try c.decodeIfPresent([String].self, forKey: .urlsToOpen) ?? urlsToOpen
        browser = try c.decodeIfPresent(String.self, forKey: .browser) ?? browser
        spotifyAction = try c.decodeIfPresent(SpotifyAction.self, forKey: .spotifyAction) ?? spotifyAction
        spotifyPlaylist = try c.decodeIfPresent(String.self, forKey: .spotifyPlaylist) ?? spotifyPlaylist
        shortcutName = try c.decodeIfPresent(String.self, forKey: .shortcutName) ?? shortcutName
        startPomodoro = try c.decodeIfPresent(Bool.self, forKey: .startPomodoro) ?? startPomodoro
        stopPomodoro = try c.decodeIfPresent(Bool.self, forKey: .stopPomodoro) ?? stopPomodoro
    }
}

// MARK: - Pomodoro-Einstellungen

struct PomodoroSettings: Equatable {
    var focusMinutes = 25
    var shortBreakMinutes = 5
    var longBreakMinutes = 15
    var sessionsUntilLongBreak = 4
    /// Wie viele Fokus-Runden insgesamt (0 = endlos)
    var totalRounds = 0
    var autoStartBreaks = true
    var autoStartFocus = false
    var playSound = true

    var preset: PomodoroPreset {
        PomodoroPreset.allCases.first { $0 != .custom && $0.matches(self) } ?? .custom
    }

    mutating func apply(_ preset: PomodoroPreset) {
        guard let v = preset.values else { return }
        focusMinutes = v.focus
        shortBreakMinutes = v.shortBreak
        longBreakMinutes = v.longBreak
        sessionsUntilLongBreak = v.rounds
    }
}

extension PomodoroSettings: Codable {
    enum CodingKeys: String, CodingKey {
        case focusMinutes, shortBreakMinutes, longBreakMinutes, sessionsUntilLongBreak, totalRounds,
             autoStartBreaks, autoStartFocus, playSound
    }

    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        focusMinutes = try c.decodeIfPresent(Int.self, forKey: .focusMinutes) ?? focusMinutes
        shortBreakMinutes = try c.decodeIfPresent(Int.self, forKey: .shortBreakMinutes) ?? shortBreakMinutes
        longBreakMinutes = try c.decodeIfPresent(Int.self, forKey: .longBreakMinutes) ?? longBreakMinutes
        sessionsUntilLongBreak = try c.decodeIfPresent(Int.self, forKey: .sessionsUntilLongBreak) ?? sessionsUntilLongBreak
        totalRounds = try c.decodeIfPresent(Int.self, forKey: .totalRounds) ?? totalRounds
        autoStartBreaks = try c.decodeIfPresent(Bool.self, forKey: .autoStartBreaks) ?? autoStartBreaks
        autoStartFocus = try c.decodeIfPresent(Bool.self, forKey: .autoStartFocus) ?? autoStartFocus
        playSound = try c.decodeIfPresent(Bool.self, forKey: .playSound) ?? playSound
    }
}

enum PomodoroPreset: String, CaseIterable, Identifiable {
    case classic, long, deep, custom

    var id: String { rawValue }

    var label: String {
        switch self {
        case .classic: return "25/5"
        case .long: return "50/10"
        case .deep: return "90/15"
        case .custom: return "Eigene"
        }
    }

    /// Fokus, kurze Pause, lange Pause, lange Pause nach X Runden
    var values: (focus: Int, shortBreak: Int, longBreak: Int, rounds: Int)? {
        switch self {
        case .classic: return (25, 5, 15, 4)
        case .long: return (50, 10, 20, 3)
        case .deep: return (90, 15, 30, 2)
        case .custom: return nil
        }
    }

    func matches(_ s: PomodoroSettings) -> Bool {
        guard let v = values else { return false }
        return s.focusMinutes == v.focus && s.shortBreakMinutes == v.shortBreak
    }
}

// MARK: - Gesamte Konfiguration

struct AppConfig: Equatable {
    /// Aktuelle Version der Einstellungsdatei (für automatische Updates alter Einstellungen).
    static let currentVersion = 4
    static let uniApps: [AppLaunch] = [
        AppLaunch(name: "Goodnotes", mode: .fullscreen),
        AppLaunch(name: "PDFgear", mode: .fullscreen),
        AppLaunch(name: "Claude", mode: .maximized),
        AppLaunch(name: "Spotify", mode: .background),
    ]
    static let defaultKeepApps = ["Xcode", "Terminal", "Finder"]

    var configVersion = AppConfig.currentVersion
    var profiles: [FocusProfile] = []
    /// Fächer für die Inbox (z.B. "Mathe"). Neue Fächer entstehen auch automatisch per #Fach.
    var subjects: [String] = []
    var quickNoteHotKey = HotKeySpec(enabled: true, key: "N")
    /// Apps, die nach dem Beenden-Befehl noch hängen, nach ein paar Sekunden hart beenden
    /// (ungespeicherte Änderungen gehen dann verloren).
    var forceQuitStuckApps = false
    /// GitHub-Repo, aus dessen Releases sich die App aktualisiert ("besitzer/name")
    var updateRepo = "kiruescha/FocusLaunher"
    /// Updates automatisch installieren (nur wenn gerade kein Pomodoro läuft)
    var autoUpdate = true
    var pomodoro = PomodoroSettings()
    var pomodoroHotKey = HotKeySpec(enabled: true, key: "T")
    var inboxHotKey = HotKeySpec(enabled: true, key: "I")
    var inboxFloating = false

    static var defaults: AppConfig {
        var uni = FocusProfile()
        uni.name = "Uni"
        uni.symbol = "graduationcap.fill"
        uni.hotKey = HotKeySpec(enabled: true, key: "U")
        uni.quitMode = .allExceptKeep
        uni.appsToKeep = AppConfig.defaultKeepApps
        uni.openReadLater = true
        uni.closeFinderWindows = true
        uni.appsToOpen = AppConfig.uniApps
        uni.urlsToOpen = []
        uni.spotifyAction = .play
        uni.spotifyPlaylist = "https://open.spotify.com/playlist/37i9dQZF1DWZeKCadgRdKQ"
        uni.startPomodoro = true

        var privat = FocusProfile()
        privat.name = "Privat"
        privat.symbol = "house.fill"
        privat.hotKey = HotKeySpec(enabled: true, key: "H")
        privat.quitMode = .listed
        privat.appsToQuit = ["Goodnotes", "PDFgear"]
        privat.confirmBeforeQuit = false
        privat.onlyWindowedApps = false
        privat.spotifyAction = .pause
        privat.stopPomodoro = true

        return AppConfig(profiles: [uni, privat])
    }

    /// Bringt Einstellungen aus älteren Versionen auf den neuesten Stand.
    mutating func migrate() {
        if configVersion < 3 {
            for i in profiles.indices {
                if profiles[i].name.lowercased() == "uni" {
                    profiles[i].appsToOpen = AppConfig.uniApps
                    profiles[i].openReadLater = true
                    for keep in AppConfig.defaultKeepApps where !profiles[i].appsToKeep.contains(where: { $0.lowercased() == keep.lowercased() }) {
                        profiles[i].appsToKeep.append(keep)
                    }
                    profiles[i].quitMode = .allExceptKeep
                    profiles[i].confirmBeforeQuit = true
                    profiles[i].onlyWindowedApps = true
                } else if profiles[i].name.lowercased() == "privat" {
                    profiles[i].appsToQuit = profiles[i].appsToQuit.map { $0 == "Preview" ? "PDFgear" : $0 }
                    profiles[i].confirmBeforeQuit = false
                    profiles[i].onlyWindowedApps = false
                }
            }
        }
        // Version 4: neue Felder haben Standardwerte, nichts muss umgebaut werden.
        configVersion = AppConfig.currentVersion
    }
}

extension AppConfig: Codable {
    enum CodingKeys: String, CodingKey {
        case configVersion, profiles, subjects, quickNoteHotKey, forceQuitStuckApps, updateRepo, autoUpdate,
             pomodoro, pomodoroHotKey, inboxHotKey, inboxFloating
    }

    init(from decoder: Decoder) throws {
        self.init()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        configVersion = try c.decodeIfPresent(Int.self, forKey: .configVersion) ?? 1
        subjects = try c.decodeIfPresent([String].self, forKey: .subjects) ?? subjects
        quickNoteHotKey = try c.decodeIfPresent(HotKeySpec.self, forKey: .quickNoteHotKey) ?? quickNoteHotKey
        forceQuitStuckApps = try c.decodeIfPresent(Bool.self, forKey: .forceQuitStuckApps) ?? forceQuitStuckApps
        updateRepo = try c.decodeIfPresent(String.self, forKey: .updateRepo) ?? updateRepo
        if updateRepo == "kiruescha/FokusLauncher" { updateRepo = "kiruescha/FocusLaunher" } // altes Ziel
        autoUpdate = try c.decodeIfPresent(Bool.self, forKey: .autoUpdate) ?? autoUpdate
        profiles = try c.decodeIfPresent([FocusProfile].self, forKey: .profiles) ?? profiles
        pomodoro = (try? c.decodeIfPresent(PomodoroSettings.self, forKey: .pomodoro)) ?? pomodoro
        pomodoroHotKey = try c.decodeIfPresent(HotKeySpec.self, forKey: .pomodoroHotKey) ?? pomodoroHotKey
        inboxHotKey = try c.decodeIfPresent(HotKeySpec.self, forKey: .inboxHotKey) ?? inboxHotKey
        inboxFloating = try c.decodeIfPresent(Bool.self, forKey: .inboxFloating) ?? inboxFloating
    }
}

// MARK: - Inbox

struct InboxItem: Identifiable, Equatable {
    enum Kind: String, Codable {
        case note, link, file
    }

    var id = UUID()
    var kind: Kind
    var title: String
    var content: String
    var created = Date()
    var done = false
    /// Fach-Tag, z.B. "Mathe"
    var subject: String?
    /// Beim Uni-Start automatisch öffnen
    var readLater = false

    var symbol: String {
        switch kind {
        case .note: return "note.text"
        case .link: return "link"
        case .file: return "doc"
        }
    }
}

extension InboxItem: Codable {
    enum CodingKeys: String, CodingKey {
        case id, kind, title, content, created, done, subject, readLater
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(kind: try c.decode(Kind.self, forKey: .kind),
                  title: try c.decodeIfPresent(String.self, forKey: .title) ?? "",
                  content: try c.decodeIfPresent(String.self, forKey: .content) ?? "")
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? id
        created = try c.decodeIfPresent(Date.self, forKey: .created) ?? created
        done = try c.decodeIfPresent(Bool.self, forKey: .done) ?? done
        subject = try c.decodeIfPresent(String.self, forKey: .subject)
        readLater = try c.decodeIfPresent(Bool.self, forKey: .readLater) ?? readLater
    }
}
