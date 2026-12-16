import AppKit
import Combine

/// Pomodoro-Timer. Rechnet immer mit einem Enddatum (Ruhezustand verfälscht nichts)
/// und speichert seinen Zustand, damit er Neustart und Update übersteht.
@MainActor
final class PomodoroTimer: ObservableObject {
    typealias Phase = PomodoroPhase

    @Published private(set) var phase: Phase = .focus
    @Published private(set) var remaining: TimeInterval = 25 * 60
    @Published private(set) var isRunning = false
    /// true, sobald eine Pomodoro-Runde begonnen hat (bis "Zurücksetzen").
    @Published private(set) var isActive = false
    @Published private(set) var completedFocusSessions = 0
    /// Fokus-Zeit und Runden von heute
    @Published private(set) var today = DayStats()

    var settings: PomodoroSettings {
        didSet {
            // Solange keine Runde läuft, zeigt der Timer sofort die neue Dauer an.
            if !isActive, settings != oldValue { remaining = duration(for: phase) }
        }
    }

    /// Aktuelle Runde (1, 2, 3 …) zum Anzeigen.
    var currentRound: Int {
        phase == .focus ? completedFocusSessions + 1 : max(1, completedFocusSessions)
    }

    private var endDate: Date?
    /// Beginn des aktuell laufenden Fokus-Abschnitts (für den Tageszähler)
    private var focusSegmentStart: Date?
    private var timer: Timer?
    private var endSound: NSSound?
    private let defaults: UserDefaults
    private let stateKey = "pomodoro.state.v1"
    private let statsKey = "pomodoro.today.v1"
    /// Wird beim Wiederherstellen gesetzt, wenn eine Phase abgelaufen ist, während die App aus war.
    private(set) var restoreMessage: String?

    init(settings: PomodoroSettings, defaults: UserDefaults = .standard) {
        self.settings = settings
        self.defaults = defaults
        self.remaining = TimeInterval(max(1, settings.focusMinutes) * 60)
        restore()
    }

    var timeString: String { TimeFormat.mmss(remaining) }

    var progress: Double {
        let full = duration(for: phase)
        return full > 0 ? 1 - remaining / full : 0
    }

    /// Fokus-Sekunden heute inklusive des gerade laufenden Abschnitts.
    var focusSecondsToday: TimeInterval {
        var total = today.rolled(to: DayStats.key(for: Date())).focusSeconds
        if let start = focusSegmentStart { total += Date().timeIntervalSince(start) }
        return total
    }

    var roundsToday: Int { today.rolled(to: DayStats.key(for: Date())).rounds }

    func duration(for phase: Phase) -> TimeInterval {
        let minutes: Int
        switch phase {
        case .focus: minutes = settings.focusMinutes
        case .shortBreak: minutes = settings.shortBreakMinutes
        case .longBreak: minutes = settings.longBreakMinutes
        }
        return TimeInterval(max(1, minutes) * 60)
    }

    // MARK: Steuerung

    func start() {
        if !isActive {
            remaining = duration(for: phase)
            isActive = true
        }
        guard !isRunning else { return }
        endDate = Date().addingTimeInterval(remaining)
        isRunning = true
        if phase == .focus { focusSegmentStart = Date() }
        startTicking()
        persist()
    }

    func pause() {
        guard isRunning else { return }
        if let endDate { remaining = max(0, endDate.timeIntervalSinceNow) }
        closeFocusSegment()
        stopTicking()
        persist()
    }

    func toggle() {
        isRunning ? pause() : start()
    }

    /// Startet eine frische Fokus-Runde.
    func startFresh() {
        reset()
        start()
    }

    func reset() {
        closeFocusSegment()
        stopTicking()
        phase = .focus
        completedFocusSessions = 0
        remaining = duration(for: .focus)
        isActive = false
        persist()
    }

    func skip() {
        guard isActive else { return }
        finishPhase(notify: false, countRound: false)
    }

    /// Verlängert die laufende Phase um ein paar Minuten.
    func extend(minutes: Int) {
        guard isActive else { return }
        if isRunning, let end = endDate {
            endDate = end.addingTimeInterval(TimeInterval(minutes * 60))
            remaining = max(0, endDate?.timeIntervalSinceNow ?? remaining)
        } else {
            remaining += TimeInterval(minutes * 60)
        }
        persist()
    }

    // MARK: Ablauf

    private func startTicking() {
        timer?.invalidate()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            // Der Timer läuft auf dem Main-RunLoop, also sind wir schon auf dem Main-Actor.
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTicking() {
        timer?.invalidate()
        timer = nil
        endDate = nil
        isRunning = false
    }

    private func tick() {
        guard let endDate else { return }
        remaining = max(0, endDate.timeIntervalSinceNow)
        if remaining <= 0 { finishPhase(notify: true, countRound: true) }
    }

    private func closeFocusSegment() {
        guard let start = focusSegmentStart else { return }
        focusSegmentStart = nil
        var stats = today.rolled(to: DayStats.key(for: Date()))
        // Nie mehr als eine ganze Fokus-Phase zählen (z.B. wenn der Mac zwischendurch geschlafen hat)
        stats.focusSeconds += min(max(0, Date().timeIntervalSince(start)), duration(for: .focus))
        today = stats
        saveStats()
    }

    private func finishPhase(notify: Bool, countRound: Bool) {
        closeFocusSegment()
        stopTicking()
        let finished = phase
        if phase == .focus {
            completedFocusSessions += 1
            if countRound {
                var stats = today.rolled(to: DayStats.key(for: Date()))
                stats.rounds += 1
                today = stats
                saveStats()
            }

            // Alle geplanten Runden geschafft? Dann ist Schluss.
            if settings.totalRounds > 0, completedFocusSessions >= settings.totalRounds {
                let rounds = completedFocusSessions
                if notify {
                    Notifier.send(title: "Alle Runden geschafft",
                                  body: "\(rounds) Fokus-Runden erledigt. Gönn dir eine richtige Pause.")
                    playEndSound()
                }
                NotchController.shared.showToast("Alle \(rounds) Runden geschafft", status: .ok)
                reset()
                return
            }
        }
        phase = Phase.next(after: finished, completedFocus: completedFocusSessions,
                           longBreakEvery: settings.sessionsUntilLongBreak)
        remaining = duration(for: phase)

        if notify {
            let body = finished == .focus
                ? "Zeit für eine \(phase.title.lowercased()) (\(Int(duration(for: phase) / 60)) Min.)."
                : "Pause vorbei. Weiter mit der nächsten Fokus-Runde."
            Notifier.send(title: "\(finished.title) beendet", body: body)
            playEndSound()
            NotchController.shared.showToast(finished == .focus
                ? "\(finished.title) beendet · \(phase.title)"
                : "Pause vorbei · weiter geht's", status: .ok)
        }

        let autoStart = phase == .focus ? settings.autoStartFocus : settings.autoStartBreaks
        if autoStart { start() } else { persist() }
    }

    /// Dezenter Ton am Ende einer Phase (leiser als der System-Standard).
    private func playEndSound() {
        guard settings.playSound else { return }
        let sound = (NSSound(named: NSSound.Name("Glass"))?.copy() as? NSSound)
            ?? (NSSound(named: NSSound.Name("Tink"))?.copy() as? NSSound)
        sound?.volume = 0.35
        sound?.play()
        endSound = sound // festhalten, solange er spielt
    }

    /// Nur für die Vorschaubilder im Build: setzt einen Anzeigezustand, ohne zu speichern.
    func applyPreview(phase: Phase, remaining: TimeInterval, running: Bool, completed: Int, today: DayStats) {
        stopTicking()
        self.phase = phase
        self.remaining = remaining
        isActive = true
        isRunning = running
        completedFocusSessions = completed
        self.today = today
    }

    // MARK: Speichern / Wiederherstellen

    private func persist() {
        let snap = PomodoroSnapshot(phase: phase, isActive: isActive, isRunning: isRunning,
                                    endDate: isRunning ? endDate : nil, remaining: remaining,
                                    completedFocusSessions: completedFocusSessions)
        if let data = try? JSONEncoder().encode(snap) { defaults.set(data, forKey: stateKey) }
    }

    private func saveStats() {
        if let data = try? JSONEncoder().encode(today) { defaults.set(data, forKey: statsKey) }
    }

    private func restore() {
        if let data = defaults.data(forKey: statsKey), let stats = try? JSONDecoder().decode(DayStats.self, from: data) {
            today = stats.rolled(to: DayStats.key(for: Date()))
        } else {
            today = DayStats(day: DayStats.key(for: Date()))
        }

        guard let data = defaults.data(forKey: stateKey),
              let snap = try? JSONDecoder().decode(PomodoroSnapshot.self, from: data) else { return }
        phase = snap.phase
        completedFocusSessions = snap.completedFocusSessions

        switch snap.resolve(now: Date()) {
        case .idle:
            remaining = duration(for: .focus)
            phase = .focus
            completedFocusSessions = 0
        case .resume(let left):
            isActive = true
            remaining = left
            if snap.isRunning {
                endDate = Date().addingTimeInterval(left)
                isRunning = true
                if phase == .focus { focusSegmentStart = Date() }
                startTicking()
            }
            Log.write("Pomodoro wiederhergestellt: \(phase.title), \(timeString) \(snap.isRunning ? "läuft" : "pausiert")")
        case .expired:
            // Phase ist abgelaufen, während die App aus war: zur nächsten Phase wechseln, pausiert.
            isActive = true
            let finished = phase
            if finished == .focus { completedFocusSessions += 1 }
            phase = Phase.next(after: finished, completedFocus: completedFocusSessions,
                               longBreakEvery: settings.sessionsUntilLongBreak)
            remaining = duration(for: phase)
            restoreMessage = "\(finished.title) ist abgelaufen · \(phase.title) bereit"
            Log.write("Pomodoro: \(finished.title) lief während des Neustarts ab")
            persist()
        }
    }
}
