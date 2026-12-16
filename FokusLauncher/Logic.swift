import Foundation

// Reine Rechenlogik ohne AppKit/SwiftUI. Wird zusätzlich vom Selbsttest (Tests/SelfTest.swift)
// im Build auf GitHub geprüft.

// MARK: - Versionen

enum VersionCompare {
    /// "3.10.0" > "3.9.2", "4.0" == "4.0.0"
    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = parts(a), pb = parts(b)
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private static func parts(_ v: String) -> [Int] {
        let clean = v.hasPrefix("v") ? String(v.dropFirst()) : v
        return clean.split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
    }
}

// MARK: - #Fach in Notizen

enum SubjectParser {
    /// Sucht "#Fach"-Tags (nur am Wortanfang, damit Link-Anker wie "seite#abschnitt" nicht zählen).
    /// Gibt den Text ohne Tags und das erste gefundene Fach zurück.
    static func extract(from raw: String) -> (text: String, subject: String?) {
        guard raw.contains("#"),
              let regex = try? NSRegularExpression(pattern: "(^|\\s)#([\\p{L}][\\p{L}\\p{N}_-]*)") else {
            return (raw, nil)
        }
        let ns = raw as NSString
        let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
        guard let first = matches.first else { return (raw, nil) }
        let subject = ns.substring(with: first.range(at: 2))
        let stripped = regex.stringByReplacingMatches(in: raw, range: NSRange(location: 0, length: ns.length),
                                                      withTemplate: "$1")
        let tidy = stripped
            .components(separatedBy: "\n")
            .map { line in line.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ") }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (tidy, subject)
    }
}

// MARK: - Pomodoro

enum PomodoroPhase: String, Codable {
    case focus, shortBreak, longBreak

    var title: String {
        switch self {
        case .focus: return "Fokus"
        case .shortBreak: return "Kurze Pause"
        case .longBreak: return "Lange Pause"
        }
    }

    var shortTitle: String {
        switch self {
        case .focus: return "FOKUS"
        case .shortBreak: return "PAUSE"
        case .longBreak: return "L. PAUSE"
        }
    }

    var symbol: String {
        self == .focus ? "scope" : "cup.and.saucer.fill"
    }

    /// Welche Phase folgt? `completedFocus` = Zahl der fertigen Fokus-Runden NACH dieser Phase.
    static func next(after phase: PomodoroPhase, completedFocus: Int, longBreakEvery: Int) -> PomodoroPhase {
        guard phase == .focus else { return .focus }
        let every = max(1, longBreakEvery)
        return completedFocus > 0 && completedFocus % every == 0 ? .longBreak : .shortBreak
    }
}

/// Gespeicherter Timer-Zustand, damit ein laufender Pomodoro Neustart und Update übersteht.
struct PomodoroSnapshot: Codable, Equatable {
    var phase: PomodoroPhase = .focus
    var isActive = false
    var isRunning = false
    /// Nur wenn `isRunning`: wann die Phase endet
    var endDate: Date?
    /// Restzeit, wenn pausiert
    var remaining: TimeInterval = 0
    var completedFocusSessions = 0

    enum Resolution: Equatable {
        /// Läuft/pausiert normal weiter mit dieser Restzeit
        case resume(remaining: TimeInterval)
        /// Phase ist abgelaufen, während die App nicht lief
        case expired
        /// Nichts aktiv
        case idle
    }

    func resolve(now: Date) -> Resolution {
        guard isActive else { return .idle }
        if isRunning {
            guard let endDate else { return .idle }
            let left = endDate.timeIntervalSince(now)
            return left > 0 ? .resume(remaining: left) : .expired
        }
        return remaining > 0 ? .resume(remaining: remaining) : .expired
    }
}

/// Tageszähler (setzt sich um Mitternacht zurück).
struct DayStats: Codable, Equatable {
    var day: String = ""
    var focusSeconds: TimeInterval = 0
    var rounds = 0

    static func key(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Gibt die Werte für `dayKey` zurück – an einem neuen Tag bei 0.
    func rolled(to dayKey: String) -> DayStats {
        day == dayKey ? self : DayStats(day: dayKey)
    }
}

// MARK: - Zeit-Texte

enum TimeFormat {
    /// 1499 s → "25:00" (aufgerundet, damit 24:59,4 als 25:00 erscheint)
    static func mmss(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded(.up)))
        return String(format: "%02d:%02d", total / 60, total % 60)
    }

    /// 6000 s → "1:40 h", 1500 s → "25 min"
    static func hoursMinutes(_ seconds: TimeInterval) -> String {
        let minutes = max(0, Int(seconds / 60))
        if minutes < 60 { return "\(minutes) min" }
        return String(format: "%d:%02d h", minutes / 60, minutes % 60)
    }
}
