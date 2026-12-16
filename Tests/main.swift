// Selbsttest der reinen Rechenlogik (FokusLauncher/Logic.swift).
// Läuft bei jedem Build auf GitHub:  swiftc FokusLauncher/Logic.swift Tests/main.swift -o build/selftest && build/selftest
import Foundation

var failures = 0
var checks = 0

func expect(_ condition: @autoclosure () -> Bool, _ what: String, line: UInt = #line) {
    checks += 1
    if !condition() {
        failures += 1
        print("  ✗ Zeile \(line): \(what)")
    }
}

// MARK: Versionen
expect(VersionCompare.isNewer("4.0.0", than: "3.1.0"), "4.0.0 > 3.1.0")
expect(VersionCompare.isNewer("3.10.0", than: "3.9.2"), "3.10.0 > 3.9.2")
expect(!VersionCompare.isNewer("3.1.0", than: "3.1.0"), "gleich ist nicht neuer")
expect(!VersionCompare.isNewer("3.1", than: "3.1.0"), "3.1 == 3.1.0")
expect(VersionCompare.isNewer("v4.0.1", than: "4.0.0"), "v-Präfix")
expect(!VersionCompare.isNewer("3.9.9", than: "4.0.0"), "älter")
expect(VersionCompare.isNewer("4.0.0-beta", than: "3.9"), "Zusatz wird ignoriert")

// MARK: #Fach
do {
    let r = SubjectParser.extract(from: "Übungsblatt 3 abgeben #Mathe")
    expect(r.subject == "Mathe" && r.text == "Übungsblatt 3 abgeben", "Fach am Ende")
    let r2 = SubjectParser.extract(from: "#TM Altklausur rechnen")
    expect(r2.subject == "TM" && r2.text == "Altklausur rechnen", "Fach am Anfang")
    let r3 = SubjectParser.extract(from: "https://example.org/seite#abschnitt")
    expect(r3.subject == nil && r3.text == "https://example.org/seite#abschnitt", "Link-Anker ist kein Fach")
    let r4 = SubjectParser.extract(from: "Ohne Tag")
    expect(r4.subject == nil && r4.text == "Ohne Tag", "kein Tag")
    let r5 = SubjectParser.extract(from: "a #Erstes b #Zweites c")
    expect(r5.subject == "Erstes" && r5.text == "a b c", "erstes Fach gewinnt, beide Tags entfernt")
    let r6 = SubjectParser.extract(from: "Nr. #3 bleibt")
    expect(r6.subject == nil, "#Zahl ist kein Fach")
    let r7 = SubjectParser.extract(from: "Zeile eins #Größen-Lehre\nZeile zwei")
    expect(r7.subject == "Größen-Lehre" && r7.text == "Zeile eins\nZeile zwei", "Umlaute, Bindestrich, mehrzeilig")
}

// MARK: Phasenfolge
expect(PomodoroPhase.next(after: .focus, completedFocus: 1, longBreakEvery: 4) == .shortBreak, "nach Runde 1 kurze Pause")
expect(PomodoroPhase.next(after: .focus, completedFocus: 4, longBreakEvery: 4) == .longBreak, "nach Runde 4 lange Pause")
expect(PomodoroPhase.next(after: .focus, completedFocus: 8, longBreakEvery: 4) == .longBreak, "nach Runde 8 lange Pause")
expect(PomodoroPhase.next(after: .shortBreak, completedFocus: 1, longBreakEvery: 4) == .focus, "nach Pause Fokus")
expect(PomodoroPhase.next(after: .longBreak, completedFocus: 4, longBreakEvery: 4) == .focus, "nach langer Pause Fokus")
expect(PomodoroPhase.next(after: .focus, completedFocus: 1, longBreakEvery: 0) == .longBreak, "0 wird wie 1 behandelt")

// MARK: Timer wiederherstellen
do {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let idle = PomodoroSnapshot()
    expect(idle.resolve(now: now) == .idle, "nichts aktiv")

    let running = PomodoroSnapshot(phase: .focus, isActive: true, isRunning: true,
                                   endDate: now.addingTimeInterval(600), remaining: 900, completedFocusSessions: 1)
    expect(running.resolve(now: now) == .resume(remaining: 600), "läuft weiter mit Restzeit bis zum Enddatum")
    expect(running.resolve(now: now.addingTimeInterval(601)) == .expired, "während des Neustarts abgelaufen")

    let paused = PomodoroSnapshot(phase: .shortBreak, isActive: true, isRunning: false,
                                  endDate: nil, remaining: 120, completedFocusSessions: 2)
    expect(paused.resolve(now: now.addingTimeInterval(99_999)) == .resume(remaining: 120), "pausiert bleibt pausiert")

    let broken = PomodoroSnapshot(phase: .focus, isActive: true, isRunning: true, endDate: nil, remaining: 5)
    expect(broken.resolve(now: now) == .idle, "läuft ohne Enddatum → verwerfen")

    // Speichern und Laden
    let data = try JSONEncoder().encode(running)
    let back = try JSONDecoder().decode(PomodoroSnapshot.self, from: data)
    expect(back == running, "Zustand übersteht Speichern/Laden")
}

// MARK: Tageszähler
do {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
    let day1 = DateComponents(calendar: calendar, year: 2026, month: 12, day: 16, hour: 23, minute: 59).date!
    let day2 = DateComponents(calendar: calendar, year: 2026, month: 12, day: 17, hour: 0, minute: 1).date!
    let k1 = DayStats.key(for: day1, calendar: calendar)
    let k2 = DayStats.key(for: day2, calendar: calendar)
    expect(k1 == "2026-12-16" && k2 == "2026-12-17", "Tages-Schlüssel")
    let stats = DayStats(day: k1, focusSeconds: 3000, rounds: 2)
    expect(stats.rolled(to: k1) == stats, "gleicher Tag bleibt")
    expect(stats.rolled(to: k2) == DayStats(day: k2), "neuer Tag beginnt bei 0")
}

// MARK: Zeit-Texte
expect(TimeFormat.mmss(1500) == "25:00", "25:00")
expect(TimeFormat.mmss(1499.4) == "25:00", "aufgerundet")
expect(TimeFormat.mmss(59) == "00:59", "00:59")
expect(TimeFormat.mmss(-3) == "00:00", "nie negativ")
expect(TimeFormat.mmss(90 * 60) == "90:00", "über eine Stunde bleibt Minuten")
expect(TimeFormat.hoursMinutes(1500) == "25 min", "25 min")
expect(TimeFormat.hoursMinutes(6000) == "1:40 h", "1:40 h")
expect(TimeFormat.hoursMinutes(0) == "0 min", "0 min")

if failures == 0 {
    print("Selbsttest: alle \(checks) Prüfungen bestanden ✓")
    exit(0)
} else {
    print("Selbsttest: \(failures) von \(checks) Prüfungen fehlgeschlagen")
    exit(1)
}
