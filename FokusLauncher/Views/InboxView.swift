import SwiftUI
import UniformTypeIdentifiers

struct InboxView: View {
    enum Filter: Hashable {
        case all
        case readLater
        case subject(String)
    }

    @EnvironmentObject private var state: AppState
    @EnvironmentObject private var inbox: InboxStore
    @State private var newText = ""
    @State private var isTargeted = false
    @State private var showDone = true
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
        inbox.items.filter { item in
            if !showDone && item.done { return false }
            switch filter {
            case .all: return true
            case .readLater: return item.readLater
            case .subject(let s): return item.subject?.lowercased() == s.lowercased()
            }
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TextField("Notiz oder Link eingeben und ⏎ drücken (#Fach ordnet zu) …", text: $newText)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                Button {
                    inbox.pasteFromClipboard()
                } label: {
                    Image(systemName: "doc.on.clipboard")
                }
                .help("Aus der Zwischenablage einfügen")
            }
            .padding([.horizontal, .top], 12)
            .padding(.bottom, 8)

            filterBar
                .padding(.horizontal, 12)
                .padding(.bottom, 8)

            ZStack {
                if visibleItems.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "tray.and.arrow.down")
                            .font(.system(size: 40))
                            .foregroundStyle(.secondary)
                        Text(emptyText)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(visibleItems) { item in
                            InboxRow(item: item, subjects: subjects)
                        }
                    }
                    .listStyle(.inset)
                }

                if isTargeted {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                        .background(Color.accentColor.opacity(0.08))
                        .padding(8)
                        .allowsHitTesting(false)
                }
            }
            .onDrop(of: [.fileURL, .url, .plainText, .utf8PlainText], isTargeted: $isTargeted) { providers in
                inbox.handleDrop(providers)
            }

            Divider()
            HStack {
                Toggle("Erledigte zeigen", isOn: $showDone)
                Toggle("Immer im Vordergrund", isOn: $state.config.inboxFloating)
                Spacer()
                Menu {
                    Button("Erledigte löschen") { inbox.removeDone() }
                    Button("Dateien-Ordner im Finder zeigen") { inbox.revealFolder() }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }
            .toggleStyle(.checkbox)
            .font(.caption)
            .padding(10)
        }
        .frame(minWidth: 380, minHeight: 400)
    }

    private var emptyText: String {
        switch filter {
        case .all: return "Zieh Dateien, PDFs, Links oder Text hier rein."
        case .readLater: return "Noch nichts für später.\nMarkiere Einträge mit dem Lesezeichen – sie öffnen sich dann beim Uni-Start."
        case .subject(let s): return "Noch nichts in „\(s)“."
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                FilterChip(title: "Alle", symbol: "tray.full", count: inbox.openCount, isSelected: filter == .all) {
                    filter = .all
                }
                FilterChip(title: "Später lesen", symbol: "bookmark.fill", count: inbox.readLaterItems.count,
                           isSelected: filter == .readLater) {
                    filter = .readLater
                }
                ForEach(subjects, id: \.self) { subject in
                    FilterChip(title: subject, symbol: nil,
                               count: inbox.items.filter { !$0.done && $0.subject?.lowercased() == subject.lowercased() }.count,
                               color: SubjectBadge.color(for: subject),
                               isSelected: filter == .subject(subject)) {
                        filter = .subject(subject)
                    }
                }
            }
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

struct FilterChip: View {
    let title: String
    let symbol: String?
    var count: Int = 0
    var color: Color = .accentColor
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol {
                    Image(systemName: symbol).font(.caption2)
                }
                Text(title).font(.caption.weight(.medium))
                if count > 0 {
                    Text("\(count)")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
                }
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .background(Capsule().fill(isSelected ? color : Color.primary.opacity(0.07)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// Farbiges Fach-Etikett (gleiches Fach → immer gleiche Farbe).
struct SubjectBadge: View {
    let subject: String

    static let palette: [Color] = [.blue, .purple, .pink, .orange, .teal, .green, .indigo, .mint, .cyan, .red]

    static func color(for subject: String) -> Color {
        let sum = subject.lowercased().unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return palette[sum % palette.count]
    }

    var body: some View {
        let color = Self.color(for: subject)
        Text(subject)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(color)
            .background(Capsule().fill(color.opacity(0.2)))
    }
}

struct InboxRow: View {
    @EnvironmentObject private var inbox: InboxStore
    let item: InboxItem
    var subjects: [String] = []

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                inbox.toggleDone(item)
            } label: {
                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(item.done ? Color.green : Color.secondary)
            }
            .buttonStyle(.plain)
            .help(item.done ? "Wieder als offen markieren" : "Abhaken")

            Image(systemName: item.symbol)
                .foregroundStyle(.secondary)
                .frame(width: 16)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.title)
                        .lineLimit(2)
                        .strikethrough(item.done)
                    if let subject = item.subject {
                        SubjectBadge(subject: subject)
                    }
                }
                if item.kind == .note, item.content != item.title {
                    Text(item.content)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                Text(item.created.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer()

            Button {
                inbox.toggleReadLater(item)
            } label: {
                Image(systemName: item.readLater ? "bookmark.fill" : "bookmark")
                    .foregroundStyle(item.readLater ? Color.orange : Color.secondary)
            }
            .buttonStyle(.plain)
            .help("Später lesen – öffnet sich automatisch beim Uni-Start")
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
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
