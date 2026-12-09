# Fokus-Launcher 🎓 (Version 3.1)

> **Neu:** Die App aktualisiert sich selbst. Einrichtung siehe [UPDATES.md](UPDATES.md).

Deine Lern-Zentrale in der **Kamera-Notch**. Fahr mit der Maus an die Notch, dann wächst wie bei einer „Dynamic Island“ ein Panel heraus. Darin findest du:

- **Uni** und **Privat** als große Buttons (dazu eventuell weitere eigene Profile)
- **Pomodoro** mit Fortschrittsring und den Presets 25/5, 50/10, 90/15 oder „Eigene“ (Fokus, Pause, lange Pause, lange Pause nach X Runden, Runden gesamt)
- **Inbox** mit Schnell-Eingabe und den 3 neuesten Einträgen
- **⚙︎** für die Einstellungen

Es gibt **kein Menüleisten-Symbol mehr**. Alles läuft über die Notch und die Tastenkürzel.

## Tastenkürzel

| Kürzel | Was passiert |
|---|---|
| ⌃⌥⌘F | **Notch-Panel auf-/zuklappen** (falls die Maus-Notch nicht reagiert) |
| ⌃⌥⌘U | **Uni** starten |
| ⌃⌥⌘H | **Privat** (Home) |
| ⌃⌥⌘T | Pomodoro Start/Pause |
| ⌃⌥⌘N | **Schnelle Notiz** (öffnet ein Eingabefeld in der Notch) |
| ⌃⌥⌘I | Inbox-Fenster |

Auf deutschen Tastaturen sind Y und Z vertauscht. Alle Kürzel lassen sich in den Einstellungen ändern.

## Was „Uni“ macht

1. Spotify pausieren und den alten Timer stoppen.
2. In der Notch fragen: **„Alles andere schließen?“**. ⏎ heißt Ja, Esc heißt Nein. Ohne Antwort zählt es nach 30 s als Nein.
3. Alle Apps mit Fenster schließen, auch solche im Vollbild oder auf anderen Schreibtischen. Ausgenommen sind **Xcode, Terminal, Finder** (Ausnahmeliste, änderbar) und die Uni-Apps.
4. **Goodnotes** und **PDFgear** im Vollbild öffnen, **Claude** maximiert. **Spotify** spielt nur im Hintergrund. Das alles lässt sich pro App einstellen.
5. Uni-Links und Inbox-Einträge mit 🔖 „Später lesen“ öffnen.
6. Pomodoro starten.

Wenn eine App nicht zugeht (zum Beispiel wegen ungespeicherter Änderungen), zeigt die Notch „Noch offen: …“ mit dem Knopf **Erzwingen**.

## Inbox

- Dateien, PDFs, Links und Text auf die **Notch** oder ins Inbox-Fenster ziehen.
- Mit **#Fach** taggen, zum Beispiel `Übungsblatt 3 abgeben #Mathe`. Das Fach wird automatisch angelegt.
- Einträge abhaken (Aufgaben), mit 🔖 als „Später lesen“ markieren und im Inbox-Fenster nach Fach filtern.

---

## Update von Version 2 (so geht's)

Deine Einstellungen und die Inbox bleiben erhalten. Das Uni-Profil wird automatisch angepasst.

**Am einfachsten (Terminal):**
1. ZIP entpacken.
2. Terminal öffnen, `cd ` tippen (mit Leerzeichen dahinter), den entpackten Ordner ins Terminal ziehen und ⏎ drücken.
3. `./build.sh install` eingeben. Das baut die App, beendet die alte Version, ersetzt sie im Programme-Ordner und startet die neue.

**Mit Xcode:** `FokusLauncher.xcodeproj` öffnen, ⌘B drücken, dann *Product → Show Build Folder in Finder* → `Products/Debug/FokusLauncher.app` in den Programme-Ordner ziehen, „Ersetzen“ wählen und doppelklicken. Eine alte laufende Kopie beendet die neue App selbst.

Danach startet die App bei jeder Anmeldung automatisch. Zum **Beenden**: ⚙︎ → Allgemein → „Fokus-Launcher beenden“. Ein erneuter Doppelklick auf die App öffnet die Einstellungen.

## Berechtigungen: welche, wofür

| Recht | Wofür | Wo |
|---|---|---|
| **Bedienungshilfen** | Apps in **Vollbild/maximiert** öffnen | Systemeinstellungen → Datenschutz & Sicherheit → Bedienungshilfen → FokusLauncher an |
| **Automation** | Spotify abspielen/pausieren, Finder-Fenster schließen | Wird beim ersten Mal abgefragt → „Erlauben“ |
| **Mitteilungen** | Hinweis am Ende einer Pomodoro-Runde | Wird beim ersten Start abgefragt |
| *keins* | Apps **schließen** und Tastenkürzel | – |

**Wichtig nach jedem Update:** Weil die App nur lokal signiert ist, vergisst macOS die Bedienungshilfen-Erlaubnis manchmal. Wenn Vollbild nicht mehr klappt: Eintrag „FokusLauncher“ dort mit **–** entfernen, dann mit **+** neu hinzufügen (oder ⚙︎ → „Erlauben …“).

## Wenn etwas nicht klappt

⚙︎ → Allgemein → **„Protokoll öffnen“**. Dort steht jeder Schritt: welche Apps geschlossen werden sollten, deine Antwort, was wirklich zugegangen ist und Fehler. Schick mir die letzten Zeilen.

Daten liegen in `~/Library/Application Support/FokusLauncher/` (`config.json`, `inbox.json`, `Inbox-Dateien/`, `log.txt`).

---

## Neuinstallation (falls du ganz neu anfängst)

Voraussetzung: macOS 14 oder neuer.

- **Ohne Xcode:** einmal `xcode-select --install` im Terminal, dann wie oben `./build.sh install`.
- **Mit Xcode:** `FokusLauncher.xcodeproj` öffnen, ▶︎ drücken. Damit die App dauerhaft läuft, wie oben beschrieben in den Programme-Ordner kopieren.
