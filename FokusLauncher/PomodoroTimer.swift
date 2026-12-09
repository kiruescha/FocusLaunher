import AppKit
import Combine

@MainActor
final class PomodoroTimer: ObservableObject {
    enum Phase: String {
        case focus, shortBreak, longBreak

        var title: String {
            switch self {
            case .focus: return "Fokus"
            case .shortBreak: return "Kurze Pause"
            case .longBreak: return "Lange Pause"
            }
        }

        var symbol: String {
            self == .focus ? "brain.head.profile" : "cup.and.saucer.fill"
        }
    }

    @Published private(set) var phase: Phase = .focus
    @Published private(set) var remaining: TimeInterval = 25 * 60
    @Published private(set) var isRunning = false
    /// true, sobald eine Pomodoro-Runde begonnen hat (bis "Zurücksetzen").
    @Published private(set) var isActive = false
    @Published private(set) var completedFocusSessions = 0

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
    private var timer: Timer?
    private var endSound: NSSound?

    init(settings: PomodoroSettings) {
        self.settings = settings
        self.remaining = TimeInterval(max(1, settings.focusMinutes) * 60)
    }

    var timeString: String {
        let total = Int(remaining.rounded(.up))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    var progress: Double {
        let full = duration(for: phase)
        return full > 0 ? 1 - remaining / full : 0
    }

    func duration(for phase: Phase) -> TimeInterval {
        let minutes: Int
        switch phase {
        case .focus: minutes = settings.focusMinutes
        case .shortBreak: minutes = settings.shortBreakMinutes
        case .longBreak: minutes = settings.longBreakMinutes
        }
        return TimeInterval(max(1, minutes) * 60)
    }

    func start() {
        if !isActive {
            remaining = duration(for: phase)
            isActive = true
        }
        guard !isRunning else { return }
        endDate = Date().addingTimeInterval(remaining)
        isRunning = true
        timer?.invalidate()
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            // Der Timer läuft auf dem Main-RunLoop, also sind wir schon auf dem Main-Actor.
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func pause() {
        guard isRunning else { return }
        if let endDate { remaining = max(0, endDate.timeIntervalSinceNow) }
        stopTicking()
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
        stopTicking()
        phase = .focus
        completedFocusSessions = 0
        remaining = duration(for: .focus)
        isActive = false
    }

    func skip() {
        guard isActive else { return }
        finishPhase(notify: false)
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
        if remaining <= 0 { finishPhase(notify: true) }
    }

    private func finishPhase(notify: Bool) {
        stopTicking()
        let finished = phase
        if phase == .focus {
            completedFocusSessions += 1

            // Alle geplanten Runden geschafft? Dann ist Schluss.
            if settings.totalRounds > 0, completedFocusSessions >= settings.totalRounds {
                let rounds = completedFocusSessions
                if notify {
                    Notifier.send(title: "Alle Runden geschafft 🎉",
                                  body: "\(rounds) Fokus-Runden erledigt. Gönn dir eine richtige Pause!")
                    playEndSound()
                }
                NotchController.shared.showToast("Alle \(rounds) Runden geschafft 🎉")
                reset()
                return
            }

            let every = max(1, settings.sessionsUntilLongBreak)
            phase = completedFocusSessions % every == 0 ? .longBreak : .shortBreak
        } else {
            phase = .focus
        }
        remaining = duration(for: phase)

        if notify {
            let body = finished == .focus
                ? "Stark! Zeit für eine \(phase.title.lowercased()) (\(Int(duration(for: phase) / 60)) Min.)."
                : "Pause vorbei. Weiter geht's mit der nächsten Fokus-Runde."
            Notifier.send(title: "\(finished.title) beendet", body: body)
            playEndSound()
            NotchController.shared.showToast(finished == .focus
                ? "\(finished.title) beendet – \(phase.title)"
                : "Pause vorbei – weiter geht's")
        }

        let autoStart = phase == .focus ? settings.autoStartFocus : settings.autoStartBreaks
        if autoStart { start() }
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
}
