import AppKit
import SwiftUI

// MARK: - Designsystem „Industrie“
//
// Ein Bedienfeld aus Graphit: Module mit nummerierten Beschriftungen, Tasten mit Lichtkante,
// Status-LEDs und eine Skala mit Teilstrichen. Nur die hier definierten Farben verwenden.

enum Theme {
    // Farben
    static let body = Color(hex: 0x0B0B0C)        // Gehäuse
    static let surface = Color(hex: 0x161618)     // Module
    static let key = Color(hex: 0x222225)         // Tasten, Eingabefelder
    static let keyHover = Color(hex: 0x29292D)
    static let inset = Color(hex: 0x080809)       // vertiefte Anzeigen
    static let line = Color(hex: 0x2F2F33)        // Haarlinien
    static let text = Color(hex: 0xECEAE4)        // warmes Weiß
    static let textDim = Color(hex: 0x8C8A85)
    static let textFaint = Color(hex: 0x5C5B57)
    static let signal = Color(hex: 0xFF5A1F)      // Signalorange
    static let ok = Color(hex: 0x3DDC84)
    static let warn = Color(hex: 0xFFC53D)
    static let error = Color(hex: 0xFF453A)
    static let ledOff = Color(hex: 0x3A3A3E)

    static let nsBody = NSColor(srgbRed: 0x0B / 255, green: 0x0B / 255, blue: 0x0C / 255, alpha: 1)

    // Maße
    static let radiusKey: CGFloat = 5
    static let radiusModule: CGFloat = 8
    static let radiusIsland: CGFloat = 22

    // Schrift
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    static func sans(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    /// Nur für die Vorschaubilder im Build: keine Einblend-Animationen, keine AppKit-Felder.
    static var snapshotMode = false

    // Bewegung
    static var reduceMotion: Bool { snapshotMode || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// Fest, ohne Nachwippen – wie eine Schublade, die einrastet.
    static var spring: Animation {
        reduceMotion ? .easeInOut(duration: 0.18) : .spring(response: 0.38, dampingFraction: 0.86)
    }

    static let press = Animation.easeOut(duration: 0.08)
    static let led = Animation.easeInOut(duration: 0.15)

    /// Farbe zu einem Status
    static func color(_ status: CheckStatus) -> Color {
        switch status {
        case .ok: return ok
        case .warn: return warn
        case .error: return error
        }
    }
}

enum CheckStatus: Int, Comparable {
    case ok, warn, error
    static func < (a: CheckStatus, b: CheckStatus) -> Bool { a.rawValue < b.rawValue }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: opacity)
    }
}

// MARK: - Beschriftungen

/// Gravierte Beschriftung: Mono, Großbuchstaben, gesperrt.
struct Engraved: View {
    let text: String
    var size: CGFloat = 9
    var color: Color = Theme.textDim
    var weight: Font.Weight = .semibold

    init(_ text: String, size: CGFloat = 9, color: Color = Theme.textDim, weight: Font.Weight = .semibold) {
        self.text = text
        self.size = size
        self.color = color
        self.weight = weight
    }

    var body: some View {
        Text(text.uppercased(with: Locale(identifier: "de_DE")))
            .font(Theme.mono(size, weight))
            .tracking(size * 0.13)
            .foregroundStyle(color)
            .lineLimit(1)
    }
}

/// Kopfzeile eines Moduls: „02  TIMER ────────── [Zusatz]“
struct ModuleHeader<Trailing: View>: View {
    let number: String
    let title: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 8) {
            Engraved(number, color: Theme.signal)
            Engraved(title, color: Theme.textDim)
            Rectangle()
                .fill(Theme.line)
                .frame(height: 1)
            trailing
        }
        .frame(height: 14)
    }
}

extension ModuleHeader where Trailing == EmptyView {
    init(number: String, title: String) {
        self.init(number: number, title: title, trailing: { EmptyView() })
    }
}

/// Ein Modul: Fläche mit Haarlinien-Rahmen und nummerierter Kopfzeile.
struct Module<Content: View, Trailing: View>: View {
    let number: String
    let title: String
    var padding: CGFloat = 12
    let trailing: Trailing
    let content: Content

    init(number: String, title: String, padding: CGFloat = 12,
         @ViewBuilder content: () -> Content, @ViewBuilder trailing: () -> Trailing) {
        self.number = number
        self.title = title
        self.padding = padding
        self.content = content()
        self.trailing = trailing()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ModuleHeader(number: number, title: title) { trailing }
            content
        }
        .padding(padding)
        .background(
            RoundedRectangle(cornerRadius: Theme.radiusModule, style: .continuous)
                .fill(Theme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.radiusModule, style: .continuous)
                .strokeBorder(Theme.line, lineWidth: 1)
        )
    }
}

extension Module where Trailing == EmptyView {
    init(number: String, title: String, padding: CGFloat = 12, @ViewBuilder content: () -> Content) {
        self.init(number: number, title: title, padding: padding, content: content, trailing: { EmptyView() })
    }
}

// MARK: - LED

struct LED: View {
    var color: Color = Theme.ok
    var isOn = true
    var size: CGFloat = 6
    /// Langsames Pulsieren (z.B. „läuft gerade“)
    var pulsing = false

    @State private var dimmed = false

    var body: some View {
        Circle()
            .fill(isOn ? color : Theme.ledOff)
            .overlay(
                Circle()
                    .fill(Color.white.opacity(isOn ? 0.35 : 0.08))
                    .frame(width: size * 0.34, height: size * 0.34)
                    .offset(x: -size * 0.14, y: -size * 0.14)
            )
            .frame(width: size, height: size)
            .shadow(color: isOn ? color.opacity(0.75) : .clear, radius: isOn ? size * 0.6 : 0)
            .opacity(pulsing && dimmed ? 0.35 : 1)
            .animation(Theme.led, value: isOn)
            .onAppear { startPulse() }
            .onChange(of: pulsing) { _, _ in startPulse() }
    }

    private func startPulse() {
        guard pulsing, !Theme.reduceMotion else {
            withAnimation(Theme.led) { dimmed = false }
            return
        }
        withAnimation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true)) { dimmed = true }
    }
}

// MARK: - Tasten

enum KeyKind {
    case normal, primary, danger, quiet
}

/// Eine Hardware-Taste: Rechteck mit Lichtkante, sinkt beim Drücken 1 pt ein.
struct KeyStyle: ButtonStyle {
    var kind: KeyKind = .normal
    var height: CGFloat? = 28
    var fullWidth = false
    var selected = false
    var hPadding: CGFloat = 10

    func makeBody(configuration: Configuration) -> some View {
        KeyBody(configuration: configuration, kind: kind, height: height, fullWidth: fullWidth,
                selected: selected, hPadding: hPadding)
    }

    private struct KeyBody: View {
        let configuration: ButtonStyleConfiguration
        let kind: KeyKind
        let height: CGFloat?
        let fullWidth: Bool
        let selected: Bool
        let hPadding: CGFloat
        @Environment(\.isEnabled) private var isEnabled
        @State private var hovering = false

        private var fill: Color {
            switch kind {
            case .primary: return Theme.signal
            case .danger: return Theme.error
            case .quiet: return hovering ? Theme.key : Color.clear
            case .normal: return hovering ? Theme.keyHover : Theme.key
            }
        }

        private var foreground: Color {
            switch kind {
            case .primary, .danger: return Color.black
            case .quiet, .normal: return selected ? Theme.text : Theme.text.opacity(0.88)
            }
        }

        var body: some View {
            let pressed = configuration.isPressed
            let shape = RoundedRectangle(cornerRadius: Theme.radiusKey, style: .continuous)
            configuration.label
                .font(Theme.mono(10.5, .semibold))
                .foregroundStyle(foreground)
                .lineLimit(1)
                .padding(.horizontal, hPadding)
                .frame(maxWidth: fullWidth ? .infinity : nil)
                .frame(height: height)
                .background(shape.fill(fill))
                .overlay(
                    shape.strokeBorder(selected ? Theme.signal.opacity(0.9)
                                       : (kind == .quiet && !hovering ? Color.clear : Theme.line),
                                       lineWidth: 1)
                )
                .overlay(alignment: .top) {
                    // Lichtkante oben
                    if kind != .quiet {
                        Rectangle()
                            .fill(Color.white.opacity(pressed ? 0 : (kind == .normal ? 0.07 : 0.25)))
                            .frame(height: 1)
                            .padding(.horizontal, 3)
                            .padding(.top, 1)
                    }
                }
                .brightness(pressed ? -0.08 : 0)
                .offset(y: pressed ? 1 : 0)
                .shadow(color: Color.black.opacity(kind == .quiet || pressed ? 0 : 0.6), radius: 0, x: 0, y: 1)
                .opacity(isEnabled ? 1 : 0.38)
                .contentShape(shape)
                .onHover { hovering = $0 }
                .animation(Theme.press, value: pressed)
        }
    }
}

/// Wahltaste mit kleiner LED (z.B. Timer-Vorlagen).
struct SelectorKey: View {
    let title: String
    let selected: Bool
    var height: CGFloat = 24
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                LED(color: Theme.signal, isOn: selected, size: 4)
                Text(title.uppercased(with: Locale(identifier: "de_DE")))
            }
        }
        .buttonStyle(KeyStyle(kind: .normal, height: height))
    }
}

/// Runde Symbol-Taste ist hier eckig: kleines Quadrat mit SF Symbol.
struct IconKey: View {
    let symbol: String
    var size: CGFloat = 26
    var kind: KeyKind = .normal
    var help: String = ""
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size * 0.42, weight: .semibold))
                .frame(width: size, height: size)
        }
        .buttonStyle(KeyStyle(kind: kind, height: size, hPadding: 0))
        .help(help)
    }
}

/// Tastenkombination wie „⌃⌥⌘U“. Die Symbole ⌃⌥⇧⌘ sitzen in der Mono-Schrift zu eng aufeinander,
/// deshalb stehen Kürzel in der normalen Systemschrift mit etwas Abstand.
struct KeyCombo: View {
    let text: String
    var size: CGFloat = 10
    var color: Color = Theme.textDim
    var weight: Font.Weight = .medium

    static func isCombo(_ text: String) -> Bool {
        text.contains { "⌃⌥⇧⌘".contains($0) }
    }

    var body: some View {
        Text(text)
            .font(Theme.sans(size, weight))
            .tracking(size * 0.2)
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
    }
}

/// Tastenkappe mit Kürzel, z.B. „⌃⌥⌘U“.
struct Keycap: View {
    let text: String
    var dim = false

    private var color: Color { dim ? Theme.textFaint : Theme.textDim }

    var body: some View {
        Group {
            if KeyCombo.isCombo(text) {
                KeyCombo(text: text, size: 9.5, color: color)
            } else {
                Text(text)
                    .font(Theme.mono(9, .medium))
                    .foregroundStyle(color)
                    .lineLimit(1)
                    .fixedSize()
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2)
        .overlay(
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .strokeBorder(Theme.line, lineWidth: 1)
        )
    }
}

/// Vertiefte Anzeige mit Ziffern.
struct Readout: View {
    let text: String
    var size: CGFloat = 12
    var color: Color = Theme.text

    var body: some View {
        Text(text)
            .font(Theme.mono(size, .medium))
            .monospacedDigit()
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 3, style: .continuous).fill(Theme.inset))
            .overlay(
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .strokeBorder(Theme.line.opacity(0.7), lineWidth: 1)
            )
    }
}

/// Vertieftes Eingabefeld.
struct InsetField<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: Theme.radiusKey, style: .continuous).fill(Theme.inset))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.radiusKey, style: .continuous)
                    .strokeBorder(Theme.line, lineWidth: 1)
            )
    }
}

/// Eckiges Kontrollkästchen.
struct SquareCheck: View {
    let checked: Bool
    var color: Color = Theme.ok
    var size: CGFloat = 13

    var body: some View {
        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
            .fill(checked ? color : Theme.inset)
            .overlay(
                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                    .strokeBorder(checked ? color : Theme.textFaint, lineWidth: 1)
            )
            .overlay {
                if checked {
                    Image(systemName: "checkmark")
                        .font(.system(size: size * 0.6, weight: .heavy))
                        .foregroundStyle(Color.black)
                }
            }
            .frame(width: size, height: size)
    }
}

/// Fach-Etikett: umrandetes Mono-Kürzel in fester Farbe je Fach.
struct SubjectTag: View {
    let subject: String

    static let palette: [Color] = [
        Color(hex: 0x7FB2FF), Color(hex: 0xC39BFF), Color(hex: 0xFF8FB1), Color(hex: 0xFFB35C),
        Color(hex: 0x5ED6C4), Color(hex: 0x9BDB6B), Color(hex: 0x8C9BFF), Color(hex: 0xFFD966),
    ]

    static func color(for subject: String) -> Color {
        let sum = subject.lowercased().unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return palette[sum % palette.count]
    }

    var body: some View {
        let color = Self.color(for: subject)
        Text(subject.uppercased(with: Locale(identifier: "de_DE")))
            .font(Theme.mono(8.5, .bold))
            .tracking(0.6)
            .lineLimit(1)
            .foregroundStyle(color)
            .padding(.horizontal, 4)
            .padding(.vertical, 1.5)
            .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(color.opacity(0.7), lineWidth: 1))
    }
}

// MARK: - Skala

/// Timer-Skala: 60 Teilstriche, jeder fünfte länger; abgelaufene Striche leuchten in der Phasenfarbe.
struct TickDial: View {
    var progress: Double
    var color: Color = Theme.signal
    var active = true

    var body: some View {
        Canvas { context, size in
            draw(in: context, size: size)
        }
    }

    private func point(_ center: CGPoint, _ angle: CGFloat, _ radius: CGFloat) -> CGPoint {
        CGPoint(x: center.x + CGFloat(cos(Double(angle))) * radius,
                y: center.y + CGFloat(sin(Double(angle))) * radius)
    }

    private func draw(in context: GraphicsContext, size: CGSize) {
        let side: CGFloat = min(size.width, size.height)
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let outer: CGFloat = side / 2 - 1
        let clamped: Double = max(0, min(1, progress))
        let lit = Int((clamped * 60).rounded(.down))
        let quarter = CGFloat.pi / 2

        for i in 0..<60 {
            let major = i % 5 == 0
            let angle: CGFloat = CGFloat(i) / 60 * 2 * CGFloat.pi - quarter
            let tick: CGFloat = major ? side * 0.11 : side * 0.06
            var path = Path()
            path.move(to: point(center, angle, outer - tick))
            path.addLine(to: point(center, angle, outer))
            let shade: Color
            if active && i < lit {
                shade = color
            } else {
                shade = major ? Theme.textFaint : Theme.line
            }
            let width: CGFloat = major ? 1.6 : 1.1
            context.stroke(path, with: .color(shade), style: StrokeStyle(lineWidth: width, lineCap: .butt))
        }

        // Zeiger: kurzer Strich an der aktuellen Position
        guard active else { return }
        let angle: CGFloat = CGFloat(clamped) * 2 * CGFloat.pi - quarter
        var hand = Path()
        hand.move(to: point(center, angle, outer - side * 0.17))
        hand.addLine(to: point(center, angle, outer))
        context.stroke(hand, with: .color(Theme.text), style: StrokeStyle(lineWidth: 2, lineCap: .butt))
    }
}

// MARK: - Logo

/// Die „Fokus-Taste“: Graphit-Taste mit orangefarbenem Ring und Punkt.
struct FocusMark: View {
    var size: CGFloat = 18

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(Theme.key)
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .strokeBorder(Theme.line, lineWidth: max(0.75, size * 0.04))
            Circle()
                .strokeBorder(Theme.signal, lineWidth: max(1, size * 0.08))
                .frame(width: size * 0.56, height: size * 0.56)
            Circle()
                .fill(Theme.signal)
                .frame(width: size * 0.18, height: size * 0.18)
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Kleinteile

struct Hairline: View {
    var vertical = false
    var body: some View {
        Rectangle()
            .fill(Theme.line)
            .frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}

/// Registriermarken in den Ecken (für Ablagefläche).
struct CornerMarks: Shape {
    var length: CGFloat = 10

    func path(in rect: CGRect) -> Path {
        var p = Path()
        let l = length
        // oben links
        p.move(to: CGPoint(x: rect.minX, y: rect.minY + l)); p.addLine(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.minX + l, y: rect.minY))
        // oben rechts
        p.move(to: CGPoint(x: rect.maxX - l, y: rect.minY)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + l))
        // unten rechts
        p.move(to: CGPoint(x: rect.maxX, y: rect.maxY - l)); p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.maxX - l, y: rect.maxY))
        // unten links
        p.move(to: CGPoint(x: rect.minX + l, y: rect.maxY)); p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - l))
        return p
    }
}

/// Modul-Inhalt erscheint versetzt von oben (wie eine Schublade).
struct DrawerIn: ViewModifier {
    let index: Int
    @State private var shown = Theme.snapshotMode

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || Theme.reduceMotion ? 0 : -6)
            .onAppear {
                guard !shown else { return }
                withAnimation(Theme.spring.delay(0.04 + Double(index) * 0.03)) { shown = true }
            }
    }
}

extension View {
    func drawerIn(_ index: Int) -> some View { modifier(DrawerIn(index: index)) }
}

// MARK: - Felder und Schalter

/// Eingabefeld im Stil des Bedienfelds. (Im Vorschau-Modus nur Text, damit es ohne Fenster gezeichnet werden kann.)
struct PlainField: View {
    let prompt: String
    @Binding var text: String
    var size: CGFloat = 12.5
    var focus: FocusState<Bool>.Binding? = nil
    var onSubmit: () -> Void = {}

    var body: some View {
        if Theme.snapshotMode {
            Text(text.isEmpty ? prompt : text)
                .font(Theme.sans(size))
                .foregroundStyle(text.isEmpty ? Theme.textFaint : Theme.text)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            if let focus {
                field.focused(focus)
            } else {
                field
            }
        }
    }

    private var field: some View {
        TextField("", text: $text, prompt: Text(prompt).foregroundColor(Theme.textFaint))
            .textFieldStyle(.plain)
            .font(Theme.sans(size))
            .foregroundStyle(Theme.text)
            .onSubmit(onSubmit)
    }
}

/// Scrollbereich. (Im Vorschau-Modus ohne Scrollen.)
struct ScrollArea<Content: View>: View {
    var axes: Axis.Set = .vertical
    @ViewBuilder var content: Content

    var body: some View {
        if Theme.snapshotMode {
            if axes == .vertical {
                VStack(spacing: 0) {
                    content
                    Spacer(minLength: 0)
                }
            } else {
                content
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .clipped()
            }
        } else {
            ScrollView(axes, showsIndicators: axes == .vertical) { content }
        }
    }
}

extension View {
    /// Für Modifikatoren, die AppKit brauchen (Drop-Ziel, Kontextmenü): In den Vorschaubildern
    /// des Builds lassen sie sich nicht zeichnen und entfallen dort.
    @ViewBuilder
    func liveOnly<Modified: View>(_ transform: (Self) -> Modified) -> some View {
        if Theme.snapshotMode {
            self
        } else {
            transform(self)
        }
    }
}

/// Kippschalter mit LED.
struct SwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            HStack(spacing: 10) {
                configuration.label
                    .frame(maxWidth: .infinity, alignment: .leading)
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Theme.inset)
                        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Theme.line, lineWidth: 1))
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(configuration.isOn ? Theme.signal : Theme.key)
                        .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .strokeBorder(configuration.isOn ? Theme.signal : Theme.textFaint, lineWidth: 1))
                        .frame(width: 16, height: 14)
                        .padding(2)
                }
                .frame(width: 36, height: 18)
                .animation(Theme.press, value: configuration.isOn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Eine Zeile in den Einstellungen: Titel, optionaler Hinweis, rechts das Bedienelement.
struct SettingRow<Control: View>: View {
    let title: String
    var detail: String? = nil
    @ViewBuilder var control: Control

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            SettingLabel(title: title, detail: detail)
            Spacer(minLength: 8)
            control
        }
        .padding(.vertical, 3)
    }
}

struct SettingLabel: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(Theme.sans(12.5, .medium))
                .foregroundStyle(Theme.text)
            if let detail, !detail.isEmpty {
                Text(detail)
                    .font(Theme.sans(11))
                    .foregroundStyle(Theme.textDim)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// Schalter-Zeile
struct SwitchRow: View {
    let title: String
    var detail: String? = nil
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            SettingLabel(title: title, detail: detail)
        }
        .toggleStyle(SwitchStyle())
        .padding(.vertical, 3)
    }
}

/// Reihe von Wahltasten (genau eine aktiv).
struct SegmentKeys<Value: Hashable>: View {
    let options: [(value: Value, label: String)]
    @Binding var selection: Value
    var height: CGFloat = 24

    var body: some View {
        HStack(spacing: 5) {
            ForEach(Array(options.enumerated()), id: \.offset) { _, option in
                SelectorKey(title: option.label, selected: selection == option.value, height: height) {
                    selection = option.value
                }
            }
        }
        // Die Tasten behalten ihre volle Beschriftung, das Feld daneben gibt nach.
        .fixedSize()
    }
}
