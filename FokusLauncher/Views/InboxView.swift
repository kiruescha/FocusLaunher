import SwiftUI
import UniformTypeIdentifiers

/// Das Inbox-Fenster: alle Einträge mit Suche und Fach-Filter, im Bedienfeld-Design.
struct InboxView: View {
    enum Filter: Hashable {
        case all
        case readLater
        case subject(String)
    }

    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var inbox: InboxStore
    @State private var newText = ""
    @State private var search = ""
    @State private var isTargeted = false
    @State private var showDone = false
    @State private var filter: Filter = .all

    /// Fächer aus den Einstellungen plus alle, die in Einträgen vorkommen.
    private var subjects: [String] {
        var result = state.config.subjects.filter { !$0.isBlank }
        for s in inbox.usedSubjects where !result.contains(where: { $0.lowercased() == s.lowercased() }) {
            result.append(s)
        }
        return result
    }

    private var visibleItems: [InboxItem] {
        inbox.matching(search).filter { item in
            if !showDone && item.done { return false }
            switch filter {
            case .all: return true
            case .readLater: return item.readLater
            case .subject(let s): return item.subject?.lowercased() == s.lowercased()
            }
        }
    }

    private var doneCount: Int { inbox.items.filter(\.done).count }

    var body: some View {
        VStack(spacing: 0) {
            // Eingabe
            HStack(spacing: 8) {
                InsetField {
                    HStack(spacing: 8) {
                        Image(systemName: "plus")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Theme.signal)
                        PlainField(prompt: "Notiz oder Link · #Fach ordnet zu", text: $newText, size: 13, onSubmit: add)
                        Keycap(text: "⏎", dim: true)
                    }
                }
                IconKey(symbol: "doc.on.clipboard", size: 30, help: "Aus der Zwischenablage einfügen") {
                    inbox.pasteFromClipboard()
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 12)
            .padding(.bottom, 8)

            // Filter
            filterBar
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            Hairline()

            // Liste
            ZStack {
                if visibleItems.isEmpty {
                    VStack(spacing: 10) {
                        ZStack {
                            CornerMarks(length: 12).stroke(Theme.line, lineWidth: 1.5)
                            Image(systemName: "arrow.down.to.line")
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(Theme.textFaint)
                        }
                        .frame(width: 84, height: 64)
                        Engraved(emptyTitle, size: 9.5, color: Theme.textDim)
                        Text(emptyText)
                            .font(Theme.sans(12))
                            .foregroundStyle(Theme.textFaint)
                            .multilineTextAlignment(.center)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollArea {
                        LazyVStack(spacing: 0) {
                            ForEach(visibleItems) { item in
                                InboxRow(item: item, subjects: subjects)
                                Hairline()
                            }
                        }
                        .padding(.horizontal, 12)
                    }
                }

                if isTargeted {
                    ZStack {
                        Theme.body.opacity(0.9)
                        CornerMarks(length: 16).stroke(Theme.signal, lineWidth: 2).padding(14)
                        Engraved("Loslassen → Inbox", size: 12, color: Theme.text, weight: .bold)
                    }
                    .allowsHitTesting(false)
                }
            }
            .onDrop(of: [.fileURL, .url, .plainText, .utf8PlainText], isTargeted: $isTargeted) { providers in
                inbox.handleDrop(providers)
            }

            // Fußzeile
            Hairline()
            HStack(spacing: 8) {
                SelectorKey(title: "ERLEDIGTE \(doneCount)", selected: showDone, height: 22) { showDone.toggle() }
                SelectorKey(title: "IM VORDERGRUND", selected: state.config.inboxFloating, height: 22) {
                    state.config.inboxFloating.toggle()
                }
                Spacer()
                if doneCount > 0 {
                    Button("ERLEDIGTE LÖSCHEN") { inbox.removeDone() }
                        .buttonStyle(KeyStyle(kind: .quiet, height: 22))
                }
                IconKey(symbol: "folder", size: 22, kind: .quiet, help: "Dateien-Ordner im Finder zeigen") {
                    inbox.revealFolder()
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 38)
        }
        .background(Theme.body)
        .foregroundStyle(Theme.text)
        .environment(\.colorScheme, .dark)
        .tint(Theme.signal)
        .frame(minWidth: 400, minHeight: 420)
    }

    private var emptyTitle: String {
        if !search.isBlank { return "Nichts gefunden" }
        switch filter {
        case .all: return "Inbox leer"
        case .readLater: return "Nichts für später"
        case .subject(let s): return "Nichts in \(s)"
        }
    }

    private var emptyText: String {
        if !search.isBlank { return "Kein Eintrag passt zu „\(search)“." }
        switch filter {
        case .all: return "Zieh Dateien, PDFs, Links oder Text hier rein."
        case .readLater: return "Markiere Einträge mit dem Lesezeichen.\nSie öffnen sich dann beim Uni-Start."
        case .subject: return "Schreib #Fach in eine Notiz, um sie zuzuordnen."
        }
    }

    private var filterBar: some View {
        HStack(spacing: 6) {
            ScrollArea(axes: .horizontal) {
                HStack(spacing: 5) {
                    SelectorKey(title: "ALLE \(inbox.openCount)", selected: filter == .all, height: 22) { filter = .all }
                    SelectorKey(title: "SPÄTER \(inbox.readLaterItems.count)", selected: filter == .readLater, height: 22) {
                        filter = .readLater
                    }
                    ForEach(subjects, id: \.self) { subject in
                        let count = inbox.items.filter { !$0.done && $0.subject?.lowercased() == subject.lowercased() }.count
                        SelectorKey(title: "#\(subject.uppercased()) \(count)", selected: filter == .subject(subject), height: 22) {
                            filter = .subject(subject)
                        }
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(height: 24)
            InsetField {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(Theme.textFaint)
                    PlainField(prompt: "Suchen", text: $search, size: 12)
                }
            }
            .frame(width: 130)
        }
    }

    private func add() {
        let text = newText
        newText = ""
        let previousFirst = inbox.items.first?.id
        inbox.addText(text)
        // Im Fach-Filter landen neue Einträge ohne eigenen #Tag automatisch in diesem Fach.
        if case .subject(let s) = filter, let first = inbox.items.first, first.id != previousFirst, first.subject == nil {
            inbox.setSubject(first, s)
        }
    }
}

struct InboxRow: View {
    @EnvironmentObject private var inbox: InboxStore
    let item: InboxItem
    var subjects: [String] = []
    @State private var hovering = false

    private static let dateFormat: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "de_DE")
        f.dateFormat = "dd.MM. HH:mm"
        return f
    }()

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                inbox.toggleDone(item)
            } label: {
                SquareCheck(checked: item.done)
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
            .help(item.done ? "Wieder als offen markieren" : "Abhaken")

            Image(systemName: item.symbol)
                .font(.system(size: 11))
                .foregroundStyle(Theme.textDim)
                .frame(width: 16)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.title)
                    .font(Theme.sans(13))
                    .foregroundStyle(item.done ? Theme.textFaint : Theme.text)
                    .strikethrough(item.done, color: Theme.textFaint)
                    .lineLimit(2)
                if item.kind == .note, item.content != item.title {
                    Text(item.content)
                        .font(Theme.sans(11.5))
                        .foregroundStyle(Theme.textDim)
                        .lineLimit(3)
                }
                HStack(spacing: 6) {
                    Engraved(Self.dateFormat.string(from: item.created), size: 7.5, color: Theme.textFaint)
                    if let subject = item.subject {
                        SubjectTag(subject: subject)
                    }
                }
            }
            Spacer(minLength: 6)

            if hovering {
                IconKey(symbol: item.kind == .note ? "doc.on.doc" : "arrow.up.right", size: 22, kind: .quiet,
                        help: item.kind == .note ? "Kopieren" : "Öffnen") {
                    inbox.open(item)
                }
            }
            Button {
                inbox.toggleReadLater(item)
            } label: {
                Image(systemName: item.readLater ? "bookmark.fill" : "bookmark")
                    .font(.system(size: 12))
                    .foregroundStyle(item.readLater ? Theme.signal : Theme.textFaint)
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Später lesen – öffnet sich automatisch beim Uni-Start")
        }
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { inbox.open(item) }
        .contextMenu {
            Button(item.kind == .note ? "Kopieren" : "Öffnen") { inbox.open(item) }
            if item.kind == .file {
                Button("Im Finder zeigen") { inbox.reveal(item) }
            }
            Button("Inhalt kopieren") { inbox.copy(item) }
            Divider()
            Menu("Fach") {
                ForEach(subjects, id: \.self) { subject in
                    Button {
                        inbox.setSubject(item, subject)
                    } label: {
                        if item.subject?.lowercased() == subject.lowercased() {
                            Label(subject, systemImage: "checkmark")
                        } else {
                            Text(subject)
                        }
                    }
                }
                if !subjects.isEmpty { Divider() }
                Button("Kein Fach") { inbox.setSubject(item, nil) }
            }
            Button(item.readLater ? "Nicht mehr später lesen" : "Später lesen") { inbox.toggleReadLater(item) }
            Button(item.done ? "Als offen markieren" : "Als erledigt markieren") { inbox.toggleDone(item) }
            Divider()
            Button("Löschen", role: .destructive) { inbox.remove(item) }
        }
    }
}
