import AppKit
import SwiftUI

/// Zeichnet die Oberfläche mit Beispieldaten in PNG-Dateien (`FokusLauncher --snapshot <Ordner>`).
/// Damit lässt sich das Design bei jedem Build auf GitHub ansehen, ohne die App von Hand zu bedienen.
@MainActor
enum Snapshotter {
    static func run(to folder: URL) -> Bool {
        guard Storage.overrideFolder != nil else {
            FileHandle.standardError.write(Data("--snapshot braucht FOKUS_DATA_DIR (eigener Daten-Ordner), abgebrochen.\n".utf8))
            return false
        }
        Theme.snapshotMode = true
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let state = AppState.shared
        let notch = NotchController.shared
        let pomodoro = state.pomodoro
        let inbox = state.inbox
        notch.setPreviewNotch(CGSize(width: 190, height: 34))

        // Beispieldaten
        state.config.subjects = ["Mathe", "TM", "Elektro"]
        if inbox.items.isEmpty {
            inbox.addText("Altklausur WS23 durchrechnen #TM")
            inbox.addText("https://moodle.tuhh.de/course/view.php?id=4711")
            inbox.addText("Übungsblatt 3 bis Freitag abgeben #Mathe")
            inbox.addText("Formelsammlung Kapitel 4 ausdrucken #Elektro")
            if let item = inbox.items.first(where: { $0.kind == .link }) { inbox.toggleReadLater(item) }
        }
        let uni = state.config.profiles.first
        state.activeProfileID = uni?.id
        let stats = DayStats(day: DayStats.key(for: Date()), focusSeconds: 100 * 60, rounds: 4)

        let allGood: [SystemCheck] = [
            SystemCheck(id: "notch", title: "Notch", detail: "Erkannt auf Integriertes Retina Display", status: .ok),
            SystemCheck(id: "ax", title: "Bedienungshilfen", detail: "Erlaubt · Vollbild und Maximieren funktionieren", status: .ok),
            SystemCheck(id: "keys", title: "Tastenkürzel", detail: "6 aktiv, keine Konflikte", status: .ok),
            SystemCheck(id: "notify", title: "Mitteilungen", detail: "Erlaubt · Hinweis am Ende jeder Phase", status: .ok),
            SystemCheck(id: "login", title: "Autostart", detail: "Startet beim Anmelden", status: .ok),
            SystemCheck(id: "update", title: "Updates", detail: "Version \(Updater.currentVersion) · aktuell", status: .ok),
        ]
        var oneIssue = allGood
        oneIssue[1] = SystemCheck(id: "ax", title: "Bedienungshilfen",
                                  detail: "Fehlt · ohne dieses Recht öffnen Apps nicht im Vollbild", status: .error,
                                  fix: .accessibility, fixTitle: "Erlauben")
        state.previewChecks = allGood

        var ok = true
        func island(_ name: String, height: CGFloat = 640) {
            let view = IslandStage(height: height)
                .environmentObject(notch)
                .environmentObject(state)
                .environmentObject(pomodoro)
                .environmentObject(inbox)
            ok = render(view, size: CGSize(width: 760, height: height), to: folder.appendingPathComponent(name)) && ok
        }

        // 1 Insel offen, Timer läuft
        pomodoro.applyPreview(phase: .focus, remaining: 16 * 60 + 42, running: true, completed: 1, today: stats)
        notch.setPreviewState(expanded: true)
        island("01-insel-offen.png")

        // 2 Zugeklappt mit laufendem Timer
        notch.setPreviewState(expanded: false)
        island("02-insel-zu-timer.png", height: 150)

        // 3 Zugeklappt mit Meldung
        notch.setPreviewState(expanded: false, toast: .init(text: "Uni aktiv", status: .ok))
        island("03-insel-meldung.png", height: 150)

        // 4 Profil-Start läuft
        notch.setPreviewState(expanded: false, run: .init(profileName: "Uni", step: 3, total: ProfileRunner.steps.count,
                                                           label: ProfileRunner.steps[3]))
        island("04-insel-start.png", height: 150)

        // 5 Schließen-Frage
        notch.setPreviewState(expanded: true,
                              question: ["Safari", "Discord", "Mail", "WhatsApp", "Vorschau", "Finder-Fenster"],
                              deselected: ["Mail"])
        island("05-insel-frage.png", height: 330)

        // 6 Schnelle Notiz
        notch.setPreviewState(expanded: true, quickNote: true)
        island("06-insel-notiz.png", height: 220)

        // 7 Pause, Timer pausiert
        pomodoro.applyPreview(phase: .shortBreak, remaining: 3 * 60 + 5, running: false, completed: 2, today: stats)
        notch.setPreviewState(expanded: true)
        island("07-insel-pause.png")

        // Einstellungen
        pomodoro.applyPreview(phase: .focus, remaining: 16 * 60 + 42, running: true, completed: 1, today: stats)
        notch.setPreviewState(expanded: false)
        func settings(_ page: SettingsPage, _ name: String, height: CGFloat = 640) {
            state.settingsPage = page
            let view = WindowStage(title: "Fokus-Launcher – Einstellungen") { SettingsView() }
                .environmentObject(state)
            ok = render(view, size: CGSize(width: 860, height: height), to: folder.appendingPathComponent(name)) && ok
        }
        state.previewChecks = oneIssue
        settings(.check, "10-einstellungen-systemcheck.png", height: 720)
        state.previewChecks = allGood
        settings(.timer, "11-einstellungen-timer.png", height: 520)
        settings(.keys, "12-einstellungen-kuerzel.png", height: 520)
        if let uni { settings(.profile(uni.id), "13-einstellungen-profil.png", height: 1180) }
        settings(.system, "14-einstellungen-system.png", height: 640)

        // Inbox-Fenster
        let inboxView = WindowStage(title: "Inbox") { InboxView() }
            .environmentObject(state)
            .environmentObject(inbox)
        ok = render(inboxView, size: CGSize(width: 460, height: 520), to: folder.appendingPathComponent("20-inbox.png")) && ok

        // Logo groß (zur Kontrolle des App-Symbols)
        let logo = ZStack { Theme.body; FocusMark(size: 160) }
        ok = render(logo, size: CGSize(width: 240, height: 240), to: folder.appendingPathComponent("30-logo.png")) && ok

        print("Vorschaubilder: \(ok ? "ok" : "FEHLER") → \(folder.path)")
        return ok
    }

    /// Zeichnet eine View in eine PNG-Datei (2×).
    private static func render<V: View>(_ view: V, size: CGSize, to url: URL) -> Bool {
        let content = view
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        renderer.proposedSize = ProposedViewSize(size)
        guard let cgImage = renderer.cgImage else {
            print("  ✗ \(url.lastPathComponent): konnte nicht gezeichnet werden")
            return false
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let data = rep.representation(using: .png, properties: [:]) else { return false }
        do {
            try data.write(to: url)
            print("  ✓ \(url.lastPathComponent) \(cgImage.width)×\(cgImage.height)")
            return true
        } catch {
            print("  ✗ \(url.lastPathComponent): \(error.localizedDescription)")
            return false
        }
    }
}

/// Bühne für die Insel: angedeuteter Schreibtisch mit Menüleiste, die Insel hängt oben in der Mitte.
private struct IslandStage: View {
    let height: CGFloat

    var body: some View {
        ZStack(alignment: .top) {
            LinearGradient(colors: [Color(hex: 0x3B4654), Color(hex: 0x222933)], startPoint: .top, endPoint: .bottom)
            // Menüleiste
            HStack(spacing: 16) {
                Image(systemName: "apple.logo").font(.system(size: 13))
                Text("Goodnotes").font(.system(size: 13, weight: .semibold))
                Text("Ablage").font(.system(size: 13))
                Text("Bearbeiten").font(.system(size: 13))
                Spacer()
                Image(systemName: "wifi").font(.system(size: 13))
                Image(systemName: "battery.75").font(.system(size: 14))
                Text("Mi. 16. Dez. 14:32").font(.system(size: 13))
            }
            .foregroundStyle(Color.white.opacity(0.9))
            .padding(.horizontal, 16)
            .frame(height: 34)
            .background(Color.black.opacity(0.28))

            IslandShell()
                .foregroundStyle(Theme.text)
        }
        .frame(height: height, alignment: .top)
        .clipped()
    }
}

/// Bühne für Fenster: Titelleiste mit Ampel-Knöpfen über dem Inhalt.
private struct WindowStage<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                HStack(spacing: 8) {
                    Circle().fill(Color(hex: 0xFF5F57)).frame(width: 12, height: 12)
                    Circle().fill(Color(hex: 0xFEBC2E)).frame(width: 12, height: 12)
                    Circle().fill(Color(hex: 0x28C840)).frame(width: 12, height: 12)
                    Spacer()
                }
                .padding(.horizontal, 12)
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.textDim)
            }
            .frame(height: 28)
            .background(Theme.body)
            content
        }
        .background(Theme.body)
    }
}
