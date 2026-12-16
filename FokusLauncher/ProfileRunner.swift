import AppKit

/// Ergebnis eines Profil-Starts.
struct RunResult {
    /// Probleme für die Anzeige (leer = alles hat geklappt)
    var problems: [String] = []
    /// Apps, die sich nicht beenden ließen (z.B. wegen ungesicherter Änderungen)
    var leftovers: [NSRunningApplication] = []
    /// Vollbild/Maximieren war gewünscht, aber die Bedienungshilfen-Berechtigung fehlt
    var needsAccessibility = false
}

/// Führt ein Profil aus: Apps beenden, Apps/Dateien/Links öffnen, Spotify, Kurzbefehl, Pomodoro.
@MainActor
final class ProfileRunner {

    static let spotifyBundleID = "com.spotify.client"
    static let finderBundleID = "com.apple.finder"

    // MARK: Was würde beendet?

    /// Welche laufenden Apps würde dieses Profil beenden? (Wird auch als Vorschau in den Einstellungen gezeigt.)
    func appsToQuit(for profile: FocusProfile, readLater: [InboxItem] = []) -> [NSRunningApplication] {
        quitPlan(for: profile, readLater: readLater).quit
    }

    /// `quit`: diese Apps werden beendet. `withoutWindow`: würden beendet, haben aber kein Fenster (bleiben offen).
    private func quitPlan(for profile: FocusProfile, readLater: [InboxItem])
        -> (quit: [NSRunningApplication], withoutWindow: [NSRunningApplication]) {
        let me = NSRunningApplication.current.processIdentifier
        let ownBundleID = Bundle.main.bundleIdentifier
        let finderID = ProfileRunner.finderBundleID
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular
                && !$0.isTerminated
                && $0.processIdentifier != me
                && $0.bundleIdentifier != finderID
                && ($0.bundleIdentifier == nil || $0.bundleIdentifier != ownBundleID)
        }
        let opening = profile.appsToOpen.map(\.name).filter { !$0.isBlank }

        switch profile.quitMode {
        case .none:
            return ([], [])

        case .listed:
            let quit = running.filter { app in
                profile.appsToQuit.contains { AppLocator.matches(app, $0) }
                    && !opening.contains { AppLocator.matches(app, $0) }
            }
            return (quit, [])

        case .allExceptKeep:
            var keep = profile.appsToKeep + opening
            if profile.spotifyAction == .play, Spotify.uri(from: profile.spotifyPlaylist) != nil {
                keep.append("Spotify")
            }
            // Der Browser wird bewusst NICHT verschont: alte private Tabs sollen zugehen.
            // Uni-Links und "Später lesen" öffnen danach in einem frischen Browserfenster.
            // (Wer den Browser behalten will, trägt ihn in die Ausnahmen ein.)

            let notKept = running.filter { app in
                !keep.contains { AppLocator.matches(app, $0) }
            }
            guard profile.onlyWindowedApps else { return (notKept, []) }

            // Nur Apps mit offenem Fenster – auch auf anderen Schreibtischen / im Vollbild oder ausgeblendet (⌘H).
            let windowed = ProfileRunner.pidsWithWindows()
            var quit: [NSRunningApplication] = []
            var withoutWindow: [NSRunningApplication] = []
            for app in notKept {
                if app.isHidden || windowed.contains(app.processIdentifier) {
                    quit.append(app)
                } else {
                    withoutWindow.append(app)
                }
            }
            return (quit, withoutWindow)
        }
    }

    /// Prozess-IDs aller Apps, die ein normales Fenster haben – auf allen Schreibtischen,
    /// im Vollbild und minimiert (nicht nur auf dem gerade sichtbaren Schreibtisch).
    static func pidsWithWindows() -> Set<pid_t> {
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements],
                                                    kCGNullWindowID) as? [[String: Any]] else { return [] }
        var pids = Set<pid_t>()
        for window in list {
            guard let layer = (window[kCGWindowLayer as String] as? NSNumber)?.intValue, layer == 0,
                  let pid = (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value else { continue }
            if let alpha = (window[kCGWindowAlpha as String] as? NSNumber)?.doubleValue, alpha <= 0 { continue }
            guard let boundsDict = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  bounds.width >= 100, bounds.height >= 100 else { continue }
            pids.insert(pid)
        }
        return pids
    }

    static func finderHasWindows() -> Bool {
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: finderBundleID).first
        else { return false }
        return pidsWithWindows().contains(finder.processIdentifier)
    }

    // MARK: Profil ausführen

    /// Schritte, die in der Insel angezeigt werden.
    static let steps = ["Vorbereiten", "Nachfragen", "Schließen", "Öffnen", "Anordnen", "Abschluss"]

    static let finderWindowsLabel = "Finder-Fenster"

    /// - Parameter confirm: Frage vor dem Schließen (bekommt die App-Namen, liefert die gewählten zurück; leer = nichts).
    /// - Parameter progress: meldet den aktuellen Schritt (Index in `steps`).
    func run(_ profile: FocusProfile,
             pomodoro: PomodoroTimer,
             inbox: InboxStore,
             forceQuitStuck: Bool,
             confirm: ([String]) async -> [String],
             progress: (Int) -> Void = { _ in }) async -> RunResult {
        var result = RunResult()
        Log.write("──────── Profil „\(profile.name)“ startet")
        progress(0)

        // (a) Vorbereiten
        if profile.spotifyAction == .pause {
            let error = Script.run(#"if application "Spotify" is running then tell application "Spotify" to pause"#)
            Log.write("Spotify pausieren: \(error ?? "ok")")
        }
        if profile.stopPomodoro {
            pomodoro.reset()
        }

        // (b) Kandidaten zum Schließen bestimmen – VOR dem Öffnen neuer Apps
        let readLater = profile.openReadLater ? inbox.readLaterItems.filter { $0.kind != .note } : []
        let plan = quitPlan(for: profile, readLater: readLater)
        let candidates = plan.quit
        let closeFinder = profile.closeFinderWindows && ProfileRunner.finderHasWindows()
        let candidateNames = candidates.map { ProfileRunner.displayName($0) }
        Log.write("Schließen-Kandidaten (\(profile.quitMode.rawValue)): "
                  + (candidateNames.isEmpty ? "keine" : candidateNames.joined(separator: ", "))
                  + (closeFinder ? " + Finder-Fenster" : ""))
        if !plan.withoutWindow.isEmpty {
            Log.write("Ohne Fenster, bleiben offen: "
                      + plan.withoutWindow.map { ProfileRunner.displayName($0) }.joined(separator: ", "))
        }

        // (c) + (d) + (e) Nachfragen und schließen
        if !candidates.isEmpty || closeFinder {
            var names = candidateNames
            if closeFinder { names.append(ProfileRunner.finderWindowsLabel) }
            var chosen = Set(names)
            if profile.confirmBeforeQuit {
                progress(1)
                let answer = await confirm(names)
                chosen = Set(answer)
                let skipped = names.filter { !chosen.contains($0) }
                Log.write("Nachfrage beantwortet: "
                          + (answer.isEmpty ? "nichts schließen"
                             : "\(answer.count) schließen" + (skipped.isEmpty ? "" : ", behalten: " + skipped.joined(separator: ", "))))
            }
            let quitApps = candidates.filter { chosen.contains(ProfileRunner.displayName($0)) }
            let doFinder = closeFinder && chosen.contains(ProfileRunner.finderWindowsLabel)
            if !quitApps.isEmpty || doFinder {
                progress(2)
                if !quitApps.isEmpty {
                    let leftovers = await quit(quitApps, forceQuitStuck: forceQuitStuck)
                    result.leftovers = leftovers
                    if !leftovers.isEmpty {
                        result.problems.append("Nicht beendet: "
                            + leftovers.map { ProfileRunner.displayName($0) }.joined(separator: ", "))
                    }
                }
                if doFinder {
                    if let error = Script.run(#"tell application "Finder" to close every window"#) {
                        Log.write("Finder-Fenster schließen: FEHLER \(error)")
                        result.problems.append("Finder-Fenster: \(error)")
                    } else {
                        Log.write("Finder-Fenster geschlossen")
                    }
                }
            }
        }

        // (f) Apps öffnen
        progress(3)
        var arrangeTargets: [WindowArranger.Target] = []
        var backgroundApps: [NSRunningApplication] = []
        for launch in profile.appsToOpen where !launch.name.isBlank {
            // Spotify läuft immer nur im Hintergrund.
            let background = launch.mode == .background || ProfileRunner.isSpotify(launch.name)
            let opened = await openApp(launch.name, background: background)
            guard opened.ok else {
                Log.write("Öffnen: \(launch.name) – NICHT gefunden")
                result.problems.append("App nicht gefunden: \(launch.name)")
                continue
            }
            Log.write("Öffnen: \(launch.name) (\(background ? "Hintergrund" : launch.mode.label)) ✓")
            guard let app = opened.app else { continue }
            if background {
                backgroundApps.append(app)
            } else {
                arrangeTargets.append(WindowArranger.Target(name: launch.name, app: app, mode: launch.mode))
            }
        }
        let wantsArranging = arrangeTargets.contains { $0.mode == .maximized || $0.mode == .fullscreen }
        if wantsArranging && !WindowArranger.isTrusted {
            result.needsAccessibility = true
        }

        // (g) Dateien öffnen (z.B. das aktuelle Skript als PDF)
        for path in profile.filesToOpen where !path.isBlank {
            let url = URL(fileURLWithPath: (path.trimmed as NSString).expandingTildeInPath)
            if !FileManager.default.fileExists(atPath: url.path) || !NSWorkspace.shared.open(url) {
                Log.write("Datei: \(url.path) – nicht gefunden")
                result.problems.append("Datei nicht gefunden: \(url.lastPathComponent)")
            } else {
                Log.write("Datei geöffnet: \(url.lastPathComponent)")
            }
        }

        // Links / Tabs öffnen
        let urls = profile.urlsToOpen.compactMap { raw -> URL? in
            var text = raw.trimmed
            guard !text.isEmpty else { return nil }
            if !text.contains("://") { text = "https://" + text }
            return URL(string: text)
        }
        if !urls.isEmpty {
            if !profile.browser.isBlank {
                if let browserURL = AppLocator.find(profile.browser) {
                    do {
                        _ = try await NSWorkspace.shared.open(urls, withApplicationAt: browserURL,
                                                              configuration: NSWorkspace.OpenConfiguration())
                        Log.write("Links geöffnet in \(profile.browser): \(urls.count)")
                    } catch {
                        Log.write("Browser: FEHLER \(error.localizedDescription)")
                        result.problems.append("Browser: \(error.localizedDescription)")
                    }
                } else {
                    result.problems.append("Browser nicht gefunden: \(profile.browser)")
                    for url in urls { NSWorkspace.shared.open(url) }
                }
            } else {
                for url in urls { NSWorkspace.shared.open(url) }
                Log.write("Links geöffnet: \(urls.count)")
            }
        }

        // "Später lesen" aus der Inbox (Links und Dateien)
        if !readLater.isEmpty {
            for item in readLater { inbox.open(item) }
            Log.write("Später lesen geöffnet: \(readLater.count)")
        }

        // (h) Spotify-Playlist (nur im Hintergrund)
        if profile.spotifyAction == .play {
            if let uri = Spotify.uri(from: profile.spotifyPlaylist) {
                let spotify = await playSpotify(uri: uri)
                if let app = spotify.app { backgroundApps.append(app) }
                if let error = spotify.error {
                    Log.write("Spotify: FEHLER \(error)")
                    result.problems.append("Spotify: \(error)")
                } else {
                    Log.write("Spotify spielt ✓")
                }
            } else if !profile.spotifyPlaylist.isBlank {
                result.problems.append("Spotify-Link nicht erkannt")
            }
        }

        // Fenster anordnen (Vollbild / maximiert) – erst jetzt, damit Dateien/Links nichts mehr verschieben
        progress(4)
        let arrangeProblems = await WindowArranger.arrange(arrangeTargets)
        result.problems.append(contentsOf: arrangeProblems)

        // Hintergrund-Apps (Spotify) wieder verstecken, falls sie sich doch gezeigt haben
        if !backgroundApps.isEmpty {
            try? await Task.sleep(nanoseconds: 300_000_000)
            for app in backgroundApps where !app.isTerminated { _ = app.hide() }
        }

        // Die erste geöffnete App nach vorne holen (wechselt auch auf ihren Vollbild-Schreibtisch)
        if let front = arrangeTargets.first?.app, !front.isTerminated {
            await bringToFront(front)
        }

        progress(5)
        // (i) Kurzbefehl (z.B. Fokus "Nicht stören" einschalten)
        if !profile.shortcutName.isBlank {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["run", profile.shortcutName.trimmed]
            do {
                try process.run()
                Log.write("Kurzbefehl gestartet: \(profile.shortcutName.trimmed)")
            } catch {
                Log.write("Kurzbefehl: FEHLER \(error.localizedDescription)")
                result.problems.append("Kurzbefehl: \(error.localizedDescription)")
            }
        }

        // (j) Pomodoro
        if profile.startPomodoro {
            pomodoro.startFresh()
        }

        Log.write("Profil „\(profile.name)“ fertig. Probleme: "
                  + (result.problems.isEmpty ? "keine" : result.problems.joined(separator: " | ")))
        return result
    }

    // MARK: Beenden

    /// Beendet die Apps freundlich (wie ⌘Q) und gibt zurück, welche danach noch laufen.
    private func quit(_ apps: [NSRunningApplication], forceQuitStuck: Bool) async -> [NSRunningApplication] {
        let targets = apps.filter { !$0.isTerminated }
        for app in targets {
            let sent = app.terminate() // Apps mit ungesicherten Änderungen fragen selbst nach.
            Log.write("Beenden: \(ProfileRunner.displayName(app)) → \(sent ? "Anfrage gesendet" : "terminate() abgelehnt")")
        }
        var left = await waitForExit(targets, timeout: 5)
        guard !left.isEmpty else {
            Log.write("Alle Apps beendet ✓")
            return []
        }

        // Zweiter Versuch
        Log.write("Noch offen nach 5 s, neuer Versuch: "
                  + left.map { ProfileRunner.displayName($0) }.joined(separator: ", "))
        for app in left { _ = app.terminate() }
        left = await waitForExit(left, timeout: 2)

        if !left.isEmpty, forceQuitStuck {
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            left = left.filter { !$0.isTerminated }
            for app in left {
                let ok = app.forceTerminate()
                Log.write("Hart beenden: \(ProfileRunner.displayName(app)) → \(ok ? "ok" : "fehlgeschlagen")")
            }
            left = await waitForExit(left, timeout: 2)
        }

        if !left.isEmpty {
            Log.write("Nicht beendet: " + left.map { ProfileRunner.displayName($0) }.joined(separator: ", "))
        }
        return left
    }

    /// Wartet, bis die Apps beendet sind (höchstens `timeout` Sekunden). Gibt die noch laufenden zurück.
    private func waitForExit(_ apps: [NSRunningApplication], timeout: TimeInterval) async -> [NSRunningApplication] {
        let deadline = Date().addingTimeInterval(timeout)
        var left = apps.filter { !$0.isTerminated }
        while !left.isEmpty && Date() < deadline {
            try? await Task.sleep(nanoseconds: 250_000_000)
            left = left.filter { !$0.isTerminated }
        }
        return left
    }

    // MARK: Öffnen

    private func openApp(_ name: String, background: Bool) async -> (ok: Bool, app: NSRunningApplication?) {
        if let url = AppLocator.find(name) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = !background
            config.hides = background
            do {
                let app = try await NSWorkspace.shared.openApplication(at: url, configuration: config)
                if background { _ = app.hide() }
                return (true, app)
            } catch {
                Log.write("Öffnen: \(name) – FEHLER \(error.localizedDescription)")
                return (false, nil)
            }
        }
        // Fallback: macOS selbst suchen lassen
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        process.arguments = background ? ["-g", "-j", "-a", name.trimmed] : ["-a", name.trimmed]
        do {
            try process.run()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return (false, nil) }
        } catch {
            return (false, nil)
        }
        // Die gestartete App suchen (kann kurz dauern)
        for _ in 0..<20 {
            if let app = NSWorkspace.shared.runningApplications.first(where: { AppLocator.matches($0, name) }) {
                return (true, app)
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return (true, nil)
    }

    /// Holt eine App nach vorne (wechselt dabei auch auf ihren Vollbild-Schreibtisch).
    private func bringToFront(_ app: NSRunningApplication) async {
        if let url = app.bundleURL {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: config)
        } else {
            _ = app.activate()
        }
    }

    /// Startet Spotify versteckt, spielt die Playlist und lässt Spotify im Hintergrund.
    private func playSpotify(uri: String) async -> (error: String?, app: NSRunningApplication?) {
        let opened = await openApp("Spotify", background: true)
        guard opened.ok else { return ("Spotify ist nicht installiert", nil) }

        // Warten, bis Spotify läuft
        var spotify = opened.app
        for _ in 0..<20 {
            if spotify == nil {
                spotify = NSRunningApplication.runningApplications(withBundleIdentifier: ProfileRunner.spotifyBundleID).first
            }
            if let running = spotify, running.isFinishedLaunching { break }
            try? await Task.sleep(nanoseconds: 500_000_000)
        }
        _ = spotify?.hide()
        try? await Task.sleep(nanoseconds: 1_500_000_000)

        let safeURI = uri.replacingOccurrences(of: "\"", with: "")
        let error = Script.run("tell application \"Spotify\" to play track \"\(safeURI)\"")
        _ = spotify?.hide() // nie nach vorne holen
        return (error, spotify)
    }

    // MARK: Hilfen

    static func isSpotify(_ name: String) -> Bool {
        let n = name.trimmed.lowercased().replacingOccurrences(of: ".app", with: "")
        return n == "spotify" || n == spotifyBundleID
    }

    static func displayName(_ app: NSRunningApplication) -> String {
        app.localizedName
            ?? app.bundleURL?.deletingPathExtension().lastPathComponent
            ?? app.bundleIdentifier
            ?? "PID \(app.processIdentifier)"
    }
}
