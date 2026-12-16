# Fokus-Launcher: automatische Updates (kostenlos)

Ab Version 3.1 aktualisiert sich der Fokus-Launcher selbst. Er schaut alle 6 Stunden auf GitHub nach einer neuen Version, lädt sie herunter, prüft die Prüfsumme, ersetzt sich und startet neu. Du musst nie wieder ein ZIP herunterladen.

Das kostet nichts: kein Apple-Developer-Konto, keine bezahlten Dienste. Die neuen Versionen baut GitHub Actions auf einem Mac von GitHub, für öffentliche Repos gratis.

## Einmalige Einrichtung (ca. 5 Minuten)

### 1. Repo
Erledigt: https://github.com/kiruescha/FocusLaunher (öffentlich). Der Name ist absichtlich so geschrieben, die App schaut genau dort nach Updates.

### 2. Feste Signatur hinterlegen (damit macOS die Rechte nach Updates behält)
Ohne diesen Schritt fragt macOS nach jedem Update erneut nach den Bedienungshilfen (für Vollbild).

Das kann nur der **Inhaber des Repos (kiruescha)**, nicht ein Collaborator.

1. Im Repo auf **Settings → Secrets and variables → Actions → New repository secret** gehen.
2. Name `SIGNING_P12`, Wert: der komplette Inhalt von `geheim/SIGNING_P12.txt` (aus dem Projektordner).
3. Noch ein Secret: Name `SIGNING_P12_PASSWORD`, Wert: der Inhalt von `geheim/SIGNING_P12_PASSWORD.txt`.

Die Dateien im Ordner `geheim/` gehören **niemals** ins Repo. Sie sind der Schlüssel deiner Signatur.

### 3. Erste Installation aus dem Release
1. Auf `github.com/kiruescha/FocusLaunher/releases` die Datei **FokusLauncher.zip** laden.
2. Die alte App beenden (⚙︎ → „Fokus-Launcher beenden“) und, falls vorhanden, Xcode stoppen.
3. Doppelklick auf das ZIP und `FokusLauncher.app` in den **Programme**-Ordner ziehen („Ersetzen“).
4. **Einmalige Gatekeeper-Freigabe**, weil die App nicht von Apple beglaubigt ist (das kostet Geld):
   - Doppelklick auf die App. macOS meldet „kann nicht geöffnet werden“, dann „Fertig“ klicken.
   - **Systemeinstellungen → Datenschutz & Sicherheit** öffnen, ganz nach unten scrollen und bei „FokusLauncher wurde blockiert“ auf **„Dennoch öffnen“** klicken. Dann mit Passwort oder Touch ID bestätigen.
   - Alternative im Terminal: `xattr -dr com.apple.quarantine /Applications/FokusLauncher.app`
5. Einmal Bedienungshilfen erlauben (⚙︎ → 01 Systemcheck → „Erlauben“).

Das ist alles. Alle späteren Updates kommen von selbst, ohne Gatekeeper-Meldung.

## Wie Updates ablaufen

- Die App prüft kurz nach dem Start und danach alle 6 Stunden. Unter ⚙︎ → **05 System & Updates** kannst du auch selbst „Prüfen“ drücken.
- Ist „automatisch installieren“ an, aktualisiert sie sich sofort, außer während ein Timer läuft (der Timer läuft nach dem Update mit der richtigen Restzeit weiter). Ist es aus, zeigt die Notch „Update verfügbar“.
- Die App kontrolliert die SHA-256-Prüfsumme und dass es wirklich der Fokus-Launcher ist. Erst dann ersetzt sie sich.
- Deine Einstellungen und die Inbox bleiben erhalten.
- Updates funktionieren nur für die App im **Programme-Ordner**, nicht beim Start aus Xcode.

## Eine neue Version veröffentlichen (macht normalerweise Claude)

1. Den Code ändern und pushen.
2. In der Datei `VERSION` die Nummer erhöhen, zum Beispiel auf `3.2.0`, und auf `main` pushen.
3. GitHub Actions baut die App (Reiter „Actions“, dauert ca. 3 Minuten) und veröffentlicht das Release.
4. Spätestens nach 6 Stunden hat sich deine App selbst aktualisiert.
