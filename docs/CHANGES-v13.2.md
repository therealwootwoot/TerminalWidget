# v13.2 – Zweitkopie der Sicherung

Bisher lagen Daten **und** Backups auf demselben PC. Geht die Festplatte kaputt, ist beides weg.

**Datei → Zweitkopie der Sicherung (KOPIE)**: Ordner wählen, zum Beispiel OneDrive, ein Netzlaufwerk oder einen USB-Stick.
Danach legt das Widget einmal am Tag eine ZIP-Datei mit deinen Daten dort ab. Die Funktion ist anfangs **aus**.

- Die letzten 10 Dateien je PC bleiben. Gelöscht werden nur Dateien mit genau diesem Namensmuster dieses PCs.
- **Nicht** enthalten: API-Schlüssel, IBKR-Token, Push-Zugang und Kurs-Zwischenspeicher.
- Ist der Ordner nicht erreichbar (Stick nicht eingesteckt), versucht es das Widget nach 6 Stunden oder beim nächsten Start wieder.
  **Zustand prüfen (HEALTH)** zeigt, wann die letzte Kopie entstanden ist.
- Zurückholen mit **Datei → Daten importieren (Zip)** (neu auch im Menü). Auf demselben PC bleiben vorhandene Schlüssel dabei erhalten;
  auf einem neuen PC trägst du sie neu ein.

**Achtung:** Die Datei ist **nicht verschlüsselt**. Wer den Ordner lesen kann, sieht Depot, Buchungen und Notizen,
auch Adressen eigener Nachrichtenquellen. Ein nicht erreichbares Netzlaufwerk kann das Fenster beim Versuch kurz anhalten.

## Fehler behoben (aus v13.0)

„Stand an einem Tag“ und „Zeitraum“ teilten sich ein Datumsfeld. Nach einem Wechsel zwischen den Ansichten konnte die
Schnellauswahl (z. B. „Dieses Jahr“) andere Daten anzeigen, als ihr Name sagt. Jetzt hat jede Ansicht ihre eigenen Felder.
