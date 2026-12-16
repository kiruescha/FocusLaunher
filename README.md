# Fokus-Launcher (Version 4)

Ein Tastendruck, und dein Mac ist im Lern-Setup. Der Fokus-Launcher läuft unsichtbar im Hintergrund und sitzt als **Bedienfeld in der Kamera-Notch**: Maus an die Notch, die Insel fährt aus.

![Die Insel](docs/bilder/insel-offen.jpg)

| Modul | Was es tut |
|---|---|
| **01 Profil** | „Uni“ und „Privat“ (und eigene Profile). Ein Klick oder ein Kürzel schließt, was stört, öffnet deine Apps, startet Musik und Timer. |
| **02 Timer** | Pomodoro mit Skala. Vorlagen 25/5, 50/10, 90/15 oder eigene Werte. Zähler für die Fokus-Zeit von heute. |
| **03 Inbox** | Notizen, Links und Dateien schnell ablegen. `#Fach` ordnet zu, das Lesezeichen merkt für den nächsten Uni-Start vor. |
| **Typenschild** | Unterste Zeile: Version und Status-LED. Grün heißt alles in Ordnung, gelb oder rot führt per Klick zum Systemcheck. |

Es gibt kein Menüleisten-Symbol. Alles läuft über die Notch und die Tastenkürzel. Auf einem Bildschirm ohne Notch sitzt die Insel oben in der Mitte der Menüleiste.

## Neu in Version 4

- **Industrie-Design**: ein Bedienfeld aus Graphit mit Tasten, Skala und Status-LEDs, einheitlich in Insel, Einstellungen und Inbox. Neues App-Symbol.
- **Schließen-Frage mit Auswahl**: Die Insel zeigt die Apps mit Häkchen. Was offen bleiben soll, wählst du ab.
- **Fortschritt beim Profil-Start**: Die Insel zeigt Schritt für Schritt, was passiert (Vorbereiten, Nachfragen, Schließen, Öffnen, Anordnen, Abschluss).
- **Timer übersteht Neustart und Update** und rechnet nach dem Ruhezustand richtig weiter. Dazu „+5 Minuten“ und ein Tageszähler.
- **Tastenkürzel aufnehmen**: Feld anklicken, Kombination drücken. Es zählt die Beschriftung deiner Tastatur (Z ist Z). Doppelte und belegte Kürzel werden rot markiert.
- **Systemcheck**: Notch, Bedienungshilfen, Kürzel, Mitteilungen, Autostart und Updates auf einen Blick, mit einer Taste, die das Problem behebt.
- **Weniger versehentliches Aufklappen**: Die Insel fährt erst aus, wenn die Maus kurz an der Notch bleibt.

Deine Einstellungen und die Inbox aus Version 3 bleiben erhalten.

## So sieht es aus

| | |
|---|---|
| ![Zugeklappt: Timer, Meldung, Profil-Start](docs/bilder/insel-zugeklappt.jpg) | ![Schließen-Frage mit Auswahl](docs/bilder/insel-frage.jpg) |
| Zugeklappt: Timer in der Notch, kurze Meldung, Fortschritt eines Profil-Starts | Die Schließen-Frage: abwählen, was offen bleiben soll |
| ![Systemcheck](docs/bilder/einstellungen-systemcheck.jpg) | ![Inbox-Fenster](docs/bilder/inbox.jpg) |
| Einstellungen mit Systemcheck | Inbox-Fenster mit Suche und Fach-Filter |

Die Bilder zeichnet der Build selbst (`FokusLauncher --snapshot`), sie zeigen also den echten Stand des Codes.

## Tastenkürzel

| Kürzel | Was passiert |
|---|---|
| ⌃⌥⌘F | Insel auf- und zuklappen (fest eingestellt) |
| ⌃⌥⌘U | Profil **Uni** starten |
| ⌃⌥⌘H | Profil **Privat** starten |
| ⌃⌥⌘T | Timer Start/Pause |
| ⌃⌥⌘N | Schnelle Notiz in die Inbox |
| ⌃⌥⌘I | Inbox-Fenster |

Ändern: ⚙︎ → **03 Tastenkürzel**, Feld anklicken, neue Kombination drücken. esc bricht ab, ⌫ entfernt das Kürzel.

## Was „Uni“ macht

1. Spotify pausieren und den alten Timer stoppen.
2. In der Insel fragen, welche Apps zugehen sollen. ⏎ schließt die angehakten, esc schließt nichts. Ohne Antwort passiert nach 30 Sekunden nichts.
3. Die gewählten Apps beenden, auch im Vollbild oder auf anderen Schreibtischen. Nie geschlossen werden **Xcode, Terminal, Finder** (Ausnahmeliste, änderbar) und die Uni-Apps.
4. **Goodnotes** und **PDFgear** im Vollbild öffnen, **Claude** maximiert, **Spotify** im Hintergrund. Das lässt sich pro App einstellen.
5. Uni-Links und Inbox-Einträge mit Lesezeichen öffnen.
6. Timer starten.

Geht eine App nicht zu (zum Beispiel wegen ungespeicherter Änderungen), zeigt die Insel „Noch offen“ mit der Taste **Erzwingen**.

## Installieren und aktualisieren

Ab Version 3.1 aktualisiert sich die App selbst, siehe [UPDATES.md](UPDATES.md). Für die erste Installation lädst du `FokusLauncher.zip` aus den [Releases](https://github.com/kiruescha/FocusLaunher/releases), ziehst die App in den Programme-Ordner und gibst sie einmal frei (Systemeinstellungen → Datenschutz & Sicherheit → „Dennoch öffnen“).

Selbst bauen (macOS 14 oder neuer, `xcode-select --install`):

```
./build.sh install   # bauen, alte Version ersetzen, starten
./build.sh test      # Selbsttest der Rechenlogik
```

Oder `FokusLauncher.xcodeproj` in Xcode öffnen und ▶︎ drücken.

## Berechtigungen

| Recht | Wofür | Wo |
|---|---|---|
| **Bedienungshilfen** | Apps im Vollbild oder maximiert öffnen | ⚙︎ → 01 Systemcheck → „Erlauben“ |
| **Automation** | Spotify steuern, Finder-Fenster schließen | macOS fragt beim ersten Mal, „Erlauben“ klicken |
| **Mitteilungen** | Hinweis am Ende einer Timer-Phase | macOS fragt beim ersten Start |

Apps schließen und Tastenkürzel brauchen kein Recht.

## Wenn etwas nicht klappt

1. ⚙︎ → **01 Systemcheck** ansehen. Jede gelbe oder rote LED hat eine Taste, die das Problem behebt.
2. Dort **Protokoll öffnen**. Im Protokoll steht jeder Schritt eines Profil-Starts: was zugehen sollte, deine Antwort, was wirklich zuging, und Fehler.

Die Daten liegen in `~/Library/Application Support/FokusLauncher/` (`config.json`, `inbox.json`, `Inbox-Dateien/`, `log.txt`).

## Für Entwickler

- Swift 5, SwiftUI und AppKit, keine fremden Abhängigkeiten. Das Designsystem steht in `FokusLauncher/Views/Theme.swift`.
- Jeder Pull Request wird auf zwei Macs von GitHub gebaut, Apple-Chip und Intel (`.github/workflows/ci.yml`): Selbsttest, Build, Xcode-Build und Vorschaubilder der Oberfläche (`FokusLauncher --snapshot <Ordner>`, als Artefakt „Vorschaubilder“, nur auf dem Apple-Chip).
- Ein Release entsteht, sobald sich `VERSION` auf `main` ändert (`.github/workflows/release.yml`).
