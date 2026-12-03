# Tastatur KI ⌨️✨

KI-Tastatur für iOS mit eigenem OpenAI-API-Schlüssel – komplett auf Deutsch, im Liquid-Glass-Design.

## Funktionen
- **Alles in der Tastatur:** Designs, KI, Übersetzen, Makros, Schnellleiste und alle Optionen über ⊞ → Einstellungen – funktioniert auch ohne App Group
- **Übersetzungsmodus:** in deiner Sprache tippen, Live-Übersetzung in 20 Sprachen, mit ↑ einfügen; kopierten Text übersetzen
- **Anpassbare Schnellleiste:** Werkzeuge wählen und sortieren (KI, Übersetzen, Ablage, Sticker, Emoji, Cursor-Trackpad, Rechner, Makros …)
- **Sticker:** in der App aus Fotos erstellen (Motiv wird automatisch freigestellt) oder aus der Zwischenablage; in der Tastatur antippen → einfügen
- **KI-Vorschläge auf Knopfdruck** (✨ in der Leiste) oder gelegentlich – keine Anfrage bei jedem Tastendruck
- **Schnelle UIKit-Tastatur** mit Tasten-Vorschau, Akzent-Auswahl, intelligenten Trefferzonen, tastaturgewichteter Autokorrektur und KI-Live-Korrektur
- **Lernt dich kennen:** Wörter, Wortfolgen, E-Mail-Adressen, Links und Nummern
- **KI-Aktionen:** Zusammenfassen, Korrigieren (mit Markierung), Formatieren, Ton, Übersetzen – auch für sehr lange Texte, mit Live-Antworten
- **21 Themes, 7 Tastenstile**, eigene Farben, Schriftarten und Hintergrundbilder
- Standardmodell **GPT-6 Luna** mit automatischem Fallback

## Neuinstallation von Tastatur KI 2.0

1. Wenn du bewusst frisch anfangen möchtest, lösche die alte App. Dadurch gehen lokale Einstellungen und gespeicherte Inhalte verloren.
2. Unter **Actions → IPA bauen** das Artefakt `Tastatur-KI-ipa` laden und die IPA mit deinem Sideload-Werkzeug signieren und installieren. App und Erweiterung brauchen dieselbe App-Group-Berechtigung. Die von AltStore mit Team-Suffix signierte Variante von `group.de.tastatur.app` wird ebenfalls erkannt.
3. Unter **Einstellungen → Allgemein → Tastatur → Tastaturen** „Tastatur KI“ hinzufügen und **Vollen Zugriff erlauben**.

### Eigene App-Gruppe beim Signieren

Die Kennung muss in der `Info.plist` unter `TastaturAppGroup` und in der Signatur unter `com.apple.security.application-groups` stehen. Das gilt für die Haupt-App und `TastaturKeyboard.appex`. Prüfe, dass die verwendeten Provisioning-Profile die Gruppe für ihre jeweilige Bundle-ID erlauben. Im Diktat-Menü steht die Gruppe, die die Haupt-App verwendet. Öffne anschließend die Tastatur mit vollem Zugriff, um den gemeinsamen Zugriff zu prüfen.

## Diktieren

1. In **Tastatur KI → Diktat** ein Modell wählen. Whisper Base, Whisper Large v3 Turbo und Whisper Large v3 können für die lokale Erkennung heruntergeladen werden. Die Cloud-Modi **OpenAI GPT** und **OpenAI Whisper** brauchen einen aktiven API-Schlüssel, den du auf der Startseite hinterlegst.
2. Eine Diktatsitzung starten und den Mikrofonzugriff erlauben. Das Mikrofon bleibt für die gewählte Zeit im Hintergrund bereit. iOS zeigt die Mikrofonanzeige. Die App speichert Audio nur während eines Diktats.
3. Zur Schreib-App wechseln. In der Tastatur auf das lila Mikrofon tippen, sprechen und dann Stopp drücken. Das Ergebnis wird ins aktuelle Textfeld eingefügt. Ein Diktat läuft bis zu 55 Sekunden. Halte die Mikrofontaste gedrückt, um den Anbieter zu wechseln.
4. Über **Tastatur KI → Diktat** kann die Sitzung jederzeit beendet werden. Nach Ablauf, einem Neustart der App oder einer Mikrofonunterbrechung muss die Sitzung erneut aktiviert werden.

iOS 27 bietet ein eigenes Systemdiktat. Für Whisper steuert die Tastatur die Aufnahme der Haupt-App über die App Group. Im Offline-Modus bleiben Audiodatei und Spracherkennung auf dem Gerät. OpenAI GPT und OpenAI Whisper senden die Aufnahme nach dem Stopp an OpenAI. Die Aufnahme wird nach Abschluss oder Abbruch gelöscht. Das Cloud-Modell `whisper-1` wird von OpenAI am 26. Februar 2027 eingestellt.

## Build
`xcodegen generate` → `xcodebuild` (siehe `.github/workflows/build.yml`). Läuft auf `macos-26` mit Xcode 26.
