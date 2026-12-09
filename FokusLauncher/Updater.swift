import AppKit
import CryptoKit

/// Kostenloses Selbst-Update über GitHub Releases.
///
/// Ablauf: Release-Info von api.github.com holen → ist die Version neuer, ZIP + Prüfsumme laden →
/// SHA-256 prüfen → entpacken → Bundle-ID prüfen → alte App ersetzen → neu starten.
/// Per URLSession geladene Dateien bekommen keine Quarantäne-Markierung, daher fragt
/// Gatekeeper bei Updates nicht nach (nur beim allerersten Download über den Browser).
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    enum Phase: Equatable {
        case idle
        case checking
        case upToDate
        case available(String)
        case installing(String)
        case failed(String)
    }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var lastCheck: Date?
    private var latest: Release?
    private var timer: Timer?

    private struct Release {
        let version: String
        let zipURL: URL
        let checksumURL: URL?
    }

    private init() {}

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// Updates gehen nur, wenn die App im Programme-Ordner liegt (nicht beim Start aus Xcode).
    static var canInstall: Bool {
        let path = Bundle.main.bundlePath
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications").path
        return path.hasPrefix("/Applications/") || path.hasPrefix(home + "/")
    }

    // MARK: Zeitplan

    func startSchedule() {
        // Kurz nach dem Start und danach alle 6 Stunden prüfen
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) {
            MainActor.assumeIsolated { Updater.shared.check(userInitiated: false) }
        }
        let t = Timer(timeInterval: 6 * 3600, repeats: true) { _ in
            MainActor.assumeIsolated { Updater.shared.check(userInitiated: false) }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: Prüfen

    func check(userInitiated: Bool) {
        if case .installing = phase { return }
        let repo = AppState.shared.config.updateRepo.trimmed
        guard repo.split(separator: "/").count == 2,
              let url = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else {
            phase = .failed("Kein gültiges Update-Repo eingestellt")
            return
        }
        phase = .checking
        Task {
            do {
                var request = URLRequest(url: url)
                request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
                request.setValue("FokusLauncher-Updater", forHTTPHeaderField: "User-Agent")
                request.cachePolicy = .reloadIgnoringLocalCacheData
                let (data, response) = try await URLSession.shared.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard status == 200 else {
                    throw UpdateError.message(status == 404
                        ? "Noch kein Release gefunden (oder das Repo ist nicht öffentlich)"
                        : "GitHub antwortet mit Status \(status)")
                }
                let release = try Self.parse(data)
                lastCheck = Date()
                latest = release
                if Self.isNewer(release.version, than: Self.currentVersion) {
                    phase = .available(release.version)
                    Log.write("Update gefunden: \(release.version) (installiert: \(Self.currentVersion))")
                    if AppState.shared.config.autoUpdate, Self.canInstall, !AppState.shared.pomodoro.isRunning {
                        install()
                    } else {
                        NotchController.shared.showToast("Update \(release.version) verfügbar – ⚙︎ → Updates")
                    }
                } else {
                    phase = .upToDate
                    if userInitiated { NotchController.shared.showToast("Fokus-Launcher ist aktuell ✓") }
                }
            } catch {
                let text = (error as? UpdateError)?.text ?? error.localizedDescription
                phase = .failed(text)
                Log.write("Update-Prüfung fehlgeschlagen: \(text)")
            }
        }
    }

    // MARK: Installieren

    func install() {
        guard let release = latest else { check(userInitiated: true); return }
        guard Self.canInstall else {
            phase = .failed("Updates nur für die App im Programme-Ordner (nicht beim Start aus Xcode)")
            return
        }
        phase = .installing(release.version)
        NotchController.shared.showToast("Update \(release.version) wird installiert …")
        Task {
            do {
                try await performInstall(release)
            } catch {
                let text = (error as? UpdateError)?.text ?? error.localizedDescription
                phase = .failed(text)
                Log.write("Update fehlgeschlagen: \(text)")
                NotchController.shared.showToast("Update fehlgeschlagen")
            }
        }
    }

    private func performInstall(_ release: Release) async throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("FokusLauncher-Update-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)

        // 1. Herunterladen
        let (tmpZip, zipResponse) = try await URLSession.shared.download(from: release.zipURL)
        guard (zipResponse as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.message("Download fehlgeschlagen") }
        let zip = work.appendingPathComponent("FokusLauncher.zip")
        try fm.moveItem(at: tmpZip, to: zip)

        // 2. Prüfsumme kontrollieren
        if let checksumURL = release.checksumURL {
            let (sumData, _) = try await URLSession.shared.data(from: checksumURL)
            let expected = String(decoding: sumData, as: UTF8.self)
                .split(whereSeparator: { $0 == " " || $0 == "\n" }).first.map(String.init)?.lowercased() ?? ""
            let actual = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
            guard !expected.isEmpty, expected == actual else { throw UpdateError.message("Prüfsumme stimmt nicht – Update abgebrochen") }
        } else {
            throw UpdateError.message("Keine Prüfsumme im Release – Update abgebrochen")
        }

        // 3. Entpacken
        let unpacked = work.appendingPathComponent("neu", isDirectory: true)
        try Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, unpacked.path])
        guard let newApp = try fm.contentsOfDirectory(at: unpacked, includingPropertiesForKeys: nil)
            .first(where: { $0.pathExtension == "app" }) else { throw UpdateError.message("Keine App im Download") }

        // 4. Ist es wirklich unsere App, in der erwarteten Version?
        guard let bundle = Bundle(url: newApp),
              bundle.bundleIdentifier == Bundle.main.bundleIdentifier else {
            throw UpdateError.message("Download ist nicht der Fokus-Launcher")
        }
        let newVersion = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        Log.write("Update entpackt: Version \(newVersion) – ersetze \(Bundle.main.bundlePath)")

        // 5. Austauschen und neu starten: ein kleines Skript wartet, bis wir beendet sind.
        let script = """
        while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
        rm -rf "$2.alt"
        mv "$2" "$2.alt" && mv "$3" "$2" && rm -rf "$2.alt"
        xattr -dr com.apple.quarantine "$2" 2>/dev/null
        open "$2"
        rm -rf "$4"
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "sh",
                             String(ProcessInfo.processInfo.processIdentifier),
                             Bundle.main.bundlePath, newApp.path, work.path]
        try process.run()
        NSApp.terminate(nil)
    }

    // MARK: Hilfen

    private enum UpdateError: Error {
        case message(String)
        var text: String { if case .message(let t) = self { return t }; return "" }
    }

    private static func parse(_ data: Data) throws -> Release {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = json["tag_name"] as? String,
              let assets = json["assets"] as? [[String: Any]] else {
            throw UpdateError.message("Release-Info nicht lesbar")
        }
        func asset(_ name: String) -> URL? {
            assets.first { ($0["name"] as? String) == name }
                .flatMap { $0["browser_download_url"] as? String }
                .flatMap(URL.init(string:))
        }
        guard let zip = asset("FokusLauncher.zip"), zip.host?.hasSuffix("github.com") == true
                || zip.host?.hasSuffix("githubusercontent.com") == true else {
            throw UpdateError.message("Im Release fehlt FokusLauncher.zip")
        }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return Release(version: version, zipURL: zip, checksumURL: asset("FokusLauncher.zip.sha256"))
    }

    /// "3.10.0" > "3.9.2"
    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private static func run(_ tool: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw UpdateError.message("\(tool) fehlgeschlagen") }
    }
}
