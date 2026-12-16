import AppKit
import UniformTypeIdentifiers
import UserNotifications

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var isBlank: Bool { trimmed.isEmpty }
}

// MARK: - Apps finden

enum AppLocator {
    private static var searchDirs: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            URL(fileURLWithPath: "/Applications"),
            URL(fileURLWithPath: "/Applications/Utilities"),
            URL(fileURLWithPath: "/Applications/Setapp"),
            URL(fileURLWithPath: "/System/Applications"),
            URL(fileURLWithPath: "/System/Applications/Utilities"),
            home.appendingPathComponent("Applications"),
        ]
    }

    /// Findet eine App anhand ihres Namens ("Goodnotes"), Pfads oder ihrer Bundle-ID.
    static func find(_ rawName: String) -> URL? {
        let name = (rawName as NSString).expandingTildeInPath.trimmed
        guard !name.isEmpty else { return nil }

        if name.hasPrefix("/") {
            return FileManager.default.fileExists(atPath: name) ? URL(fileURLWithPath: name) : nil
        }
        if name.contains("."), !name.contains(" "),
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: name) {
            return url
        }

        let wanted = name.lowercased().replacingOccurrences(of: ".app", with: "")
        var prefixMatch: URL?
        for dir in searchDirs {
            guard let items = try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for item in items where item.pathExtension == "app" {
                let fileName = item.deletingPathExtension().lastPathComponent.lowercased()
                let shownName = FileManager.default.displayName(atPath: item.path)
                    .lowercased().replacingOccurrences(of: ".app", with: "")
                if fileName == wanted || shownName == wanted { return item }
                if prefixMatch == nil, wanted.count >= 4,
                   fileName.hasPrefix(wanted) || shownName.hasPrefix(wanted) {
                    prefixMatch = item
                }
            }
        }
        return prefixMatch
    }

    /// Passt eine laufende App zu einem Eintrag aus der Liste?
    static func matches(_ app: NSRunningApplication, _ rawName: String) -> Bool {
        let wanted = rawName.trimmed.lowercased().replacingOccurrences(of: ".app", with: "")
        guard !wanted.isEmpty else { return false }
        var names: [String] = []
        if let n = app.localizedName { names.append(n.lowercased()) }
        if let b = app.bundleIdentifier { names.append(b.lowercased()) }
        if let u = app.bundleURL { names.append(u.deletingPathExtension().lastPathComponent.lowercased()) }
        if names.contains(wanted) { return true }
        if wanted.count >= 4 { return names.contains { $0.hasPrefix(wanted) } }
        return false
    }

    static var runningAppNames: [String] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0 != NSRunningApplication.current }
            .compactMap { $0.localizedName }
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
}

// MARK: - AppleScript

@MainActor
enum Script {
    /// Führt AppleScript aus. Gibt bei einem Fehler die Fehlermeldung zurück, sonst nil.
    @discardableResult
    static func run(_ source: String) -> String? {
        guard let script = NSAppleScript(source: source) else { return "Ungültiges Skript" }
        var error: NSDictionary?
        script.executeAndReturnError(&error)
        if let error {
            return (error[NSAppleScript.errorMessage] as? String) ?? "AppleScript-Fehler"
        }
        return nil
    }
}

// MARK: - Spotify

enum Spotify {
    /// Wandelt einen Teilen-Link ("https://open.spotify.com/playlist/…") in eine Spotify-URI um.
    static func uri(from input: String) -> String? {
        let text = input.trimmed
        guard !text.isEmpty else { return nil }
        if text.hasPrefix("spotify:") { return text }
        guard let url = URL(string: text), let host = url.host, host.contains("spotify.com") else { return nil }
        let parts = url.pathComponents.filter { $0 != "/" && !$0.hasPrefix("intl-") }
        guard parts.count >= 2 else { return nil }
        return "spotify:\(parts[parts.count - 2]):\(parts[parts.count - 1])"
    }
}

// MARK: - Mitteilungen

enum Notifier {
    static func requestPermission() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func send(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { _ in }
    }
}

// MARK: - Datei-/App-Auswahl

@MainActor
enum Panels {
    static func pickApps() -> [String] {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.prompt = "Hinzufügen"
        guard panel.runModal() == .OK else { return [] }
        return panel.urls.map { $0.deletingPathExtension().lastPathComponent }
    }

    static func pickFiles() -> [String] {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.prompt = "Hinzufügen"
        guard panel.runModal() == .OK else { return [] }
        return panel.urls.map { $0.path }
    }
}

// MARK: - Speicherort

/// Wo Einstellungen, Inbox und Protokoll liegen: ~/Library/Application Support/FokusLauncher.
/// Für Tests und Vorschaubilder lässt sich der Ort mit der Umgebungsvariable FOKUS_DATA_DIR umlenken.
enum Storage {
    static let overrideFolder: URL? = {
        guard let path = ProcessInfo.processInfo.environment["FOKUS_DATA_DIR"], !path.isEmpty else { return nil }
        return URL(fileURLWithPath: path, isDirectory: true)
    }()

    static let folder: URL = {
        let folder: URL
        if let overrideFolder {
            folder = overrideFolder
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            folder = base.appendingPathComponent("FokusLauncher", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    static var defaults: UserDefaults {
        if overrideFolder != nil, let suite = UserDefaults(suiteName: "local.fokuslauncher.preview") { return suite }
        return .standard
    }
}

// MARK: - Protokoll

/// Einfaches Protokoll (nur anhängen) unter ~/Library/Application Support/FokusLauncher/log.txt.
/// Hilft bei der Fehlersuche ("Warum wurde App X nicht geschlossen?"). Bleibt unter ~200 KB.
enum Log {
    static let fileURL: URL = Storage.folder.appendingPathComponent("log.txt")

    private static let maxBytes = 200_000
    private static let queue = DispatchQueue(label: "FokusLauncher.Log")
    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return f
    }()

    static func write(_ message: String) {
        let date = Date()
        queue.async {
            let line = "\(Log.formatter.string(from: date))  \(message)\n"
            guard let data = line.data(using: .utf8) else { return }
            let fm = FileManager.default
            let path = Log.fileURL.path

            if !fm.fileExists(atPath: path) {
                fm.createFile(atPath: path, contents: nil)
            } else if let attrs = try? fm.attributesOfItem(atPath: path),
                      let size = (attrs[.size] as? NSNumber)?.intValue, size > Log.maxBytes,
                      let old = try? Data(contentsOf: Log.fileURL) {
                // Nur die neuere Hälfte behalten
                let tail = old.suffix(Log.maxBytes / 2)
                try? Data(tail).write(to: Log.fileURL, options: .atomic)
            }

            guard let handle = try? FileHandle(forWritingTo: Log.fileURL) else { return }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        }
    }
}
