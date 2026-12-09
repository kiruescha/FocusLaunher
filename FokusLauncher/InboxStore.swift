import AppKit
import Combine
import UniformTypeIdentifiers

/// Die "Box", in die man Dateien, Links und Notizen werfen kann.
@MainActor
final class InboxStore: ObservableObject {
    @Published private(set) var items: [InboxItem] = []

    /// Hier landen Kopien der hineingezogenen Dateien.
    let filesFolder: URL
    private let dataFile: URL

    init(baseFolder: URL) {
        filesFolder = baseFolder.appendingPathComponent("Inbox-Dateien", isDirectory: true)
        dataFile = baseFolder.appendingPathComponent("inbox.json")
        try? FileManager.default.createDirectory(at: filesFolder, withIntermediateDirectories: true)
        load()
    }

    var openCount: Int { items.filter { !$0.done }.count }

    /// Offene Einträge mit "Später lesen" (werden z.B. beim Uni-Start automatisch geöffnet).
    var readLaterItems: [InboxItem] { items.filter { !$0.done && $0.readLater } }

    /// Alle Fächer, die in Einträgen vorkommen.
    var usedSubjects: [String] {
        var seen: [String] = []
        for item in items {
            if let s = item.subject, !s.isBlank, !seen.contains(where: { $0.lowercased() == s.lowercased() }) {
                seen.append(s)
            }
        }
        return seen
    }

    // MARK: Hinzufügen

    /// Notiz oder Link hinzufügen. "#Mathe" im Text ordnet den Eintrag dem Fach "Mathe" zu
    /// (der Tag wird aus dem Text entfernt, das Fach wird bei Bedarf in den Einstellungen angelegt).
    func addText(_ raw: String) {
        let (cleaned, tag) = Self.extractSubject(from: raw)
        let text = cleaned.trimmed
        guard !text.isEmpty else { return }

        var subject: String?
        if let tag {
            let known = AppState.shared.config.subjects.first { $0.lowercased() == tag.lowercased() }
            subject = known ?? tag
            AppState.shared.addSubjectIfNeeded(subject ?? tag)
        }

        if !text.contains("\n"), !text.contains(" "), let url = URL(string: text), let scheme = url.scheme?.lowercased(),
           ["http", "https"].contains(scheme) {
            addLink(url, subject: subject)
        } else {
            let firstLine = text.components(separatedBy: .newlines).first ?? text
            insert(InboxItem(kind: .note, title: String(firstLine.prefix(80)), content: text, subject: subject))
        }
    }

    /// Sucht "#Fach"-Tags (nur am Wortanfang, damit z.B. Link-Anker wie "seite#abschnitt" nicht zählen).
    /// Gibt den Text ohne Tags und das erste gefundene Fach zurück.
    static func extractSubject(from raw: String) -> (text: String, subject: String?) {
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
        // doppelte Leerzeichen, die durch das Entfernen entstehen, aufräumen
        let tidy = stripped
            .components(separatedBy: "\n")
            .map { line in line.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ") }
            .joined(separator: "\n")
        return (tidy, subject)
    }

    func addLink(_ url: URL, subject: String? = nil) {
        if url.isFileURL { addFile(url, subject: subject); return }
        insert(InboxItem(kind: .link, title: url.host ?? url.absoluteString, content: url.absoluteString,
                         subject: subject))
    }

    func addFile(_ source: URL, subject: String? = nil) {
        let fm = FileManager.default
        var target = filesFolder.appendingPathComponent(source.lastPathComponent)
        var counter = 2
        while fm.fileExists(atPath: target.path) {
            let base = source.deletingPathExtension().lastPathComponent
            let ext = source.pathExtension
            target = filesFolder.appendingPathComponent(ext.isEmpty ? "\(base) \(counter)" : "\(base) \(counter).\(ext)")
            counter += 1
        }
        do {
            try fm.copyItem(at: source, to: target)
            insert(InboxItem(kind: .file, title: target.lastPathComponent, content: target.path, subject: subject))
        } catch {
            // Kopieren ging nicht (z.B. keine Berechtigung): dann nur auf das Original verweisen.
            insert(InboxItem(kind: .file, title: source.lastPathComponent, content: source.path, subject: subject))
        }
    }

    /// Verarbeitet Drag & Drop (Dateien, Links, Text).
    func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        var handled = false
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier)
                || provider.canLoadObject(ofClass: NSURL.self) {
                handled = true
                _ = provider.loadObject(ofClass: NSURL.self) { object, _ in
                    guard let nsurl = object as? NSURL else { return }
                    let url = nsurl as URL
                    Task { @MainActor in self.addLink(url) }
                }
            } else if provider.canLoadObject(ofClass: NSString.self) {
                handled = true
                _ = provider.loadObject(ofClass: NSString.self) { object, _ in
                    guard let text = object as? NSString else { return }
                    let string = text as String
                    Task { @MainActor in self.addText(string) }
                }
            }
        }
        return handled
    }

    /// Fügt den Inhalt der Zwischenablage hinzu.
    func pasteFromClipboard() {
        let pb = NSPasteboard.general
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: nil) as? [URL], !urls.isEmpty {
            urls.forEach { addLink($0) }
        } else if let text = pb.string(forType: .string) {
            addText(text)
        }
    }

    // MARK: Bearbeiten

    func toggleDone(_ item: InboxItem) {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[i].done.toggle()
        save()
    }

    func toggleReadLater(_ item: InboxItem) {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        items[i].readLater.toggle()
        save()
    }

    func setSubject(_ item: InboxItem, _ subject: String?) {
        guard let i = items.firstIndex(where: { $0.id == item.id }) else { return }
        let value = subject?.trimmed
        items[i].subject = (value?.isEmpty ?? true) ? nil : value
        save()
    }

    func remove(_ item: InboxItem) {
        if item.kind == .file, item.content.hasPrefix(filesFolder.path) {
            try? FileManager.default.trashItem(at: URL(fileURLWithPath: item.content), resultingItemURL: nil)
        }
        items.removeAll { $0.id == item.id }
        save()
    }

    func removeDone() {
        items.filter(\.done).forEach { remove($0) }
    }

    func open(_ item: InboxItem) {
        switch item.kind {
        case .note:
            copy(item)
        case .link:
            if let url = URL(string: item.content) { NSWorkspace.shared.open(url) }
        case .file:
            NSWorkspace.shared.open(URL(fileURLWithPath: item.content))
        }
    }

    func reveal(_ item: InboxItem) {
        guard item.kind == .file else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.content)])
    }

    func copy(_ item: InboxItem) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(item.content, forType: .string)
    }

    func revealFolder() {
        NSWorkspace.shared.open(filesFolder)
    }

    // MARK: Speichern

    private func insert(_ item: InboxItem) {
        items.insert(item, at: 0)
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: dataFile) else { return }
        items = (try? JSONDecoder().decode([InboxItem].self, from: data)) ?? []
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(items) {
            try? data.write(to: dataFile, options: .atomic)
        }
    }
}
