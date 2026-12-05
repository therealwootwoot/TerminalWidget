# v21.0 – Abschluss der Roadmap bis 21.0 (2026-12-05)

Fasst die Schritte seit 20.8 zusammen. Einzelheiten stehen in den Versionsnotizen der jeweiligen Version.

| Version | Inhalt |
|---|---|
| 20.8.1 | IBKR-Flex-Import: offene Positionen nur vom neuesten Tag, Devisenzeilen werden gezählt statt gebucht, Testskript für PowerShell 5.1 korrigiert |
| 20.9 | Abnahme-Korrekturen aus `widget.log`: Ruhezustand nicht mehr als Hänger, Google-News-Quellen mit Namen der Suche |
| 20.10 | Starttempo: fünf Rechenkern-Teile erst beim Gebrauch, Meldung zum Speicherort (Netzlaufwerk) in Log und HEALTH |
| 20.11 | Esc schließt jedes Fenster der Dialog-Vorlage (große Fensterumbauten bewusst übersprungen) |
| 20.12 | Swing: längste Verlustserie; Tray-Tooltip mit Countdown bis Öffnung/Schluss |
| 20.13 | Depotübertrag zwischen Depots; Korrektur: Marktkurs eines Mitarbeiterkaufs ging beim Neustart verloren; HEALTH-Hinweis zur Zweitkopie |
| 20.14 | Steuer-Schätzung (KESt); Korrektur: "Erhalten (gebucht)" bei den Dividenden zeigte immer 0 |
| 21.0 | Versionsnotizen, Tests für Version und Notizen, Roadmap-Stand |

## Roadmap-Ideen: Stand
- Schon vorher gebaut: I1 (eine Renditemethode, 15.4), I2 (Doppelte Buchungen, 15.1 und Import), I3 (Risiko unter 3 Monaten ausgeblendet), I4 teilweise (Fadenkreuz, Einstandslinie und Marken im Positionschart), I6 (Tageswerte, Kalender, Dividenden 12 Monate), I7 (News-Standard "Depot"), Mitarbeiteraktien (15.2).
- Neu in dieser Runde: I5 Depotübertrag (20.13), I8 Hinweis Zweitkopie (20.13), I9 Tray-Countdown (20.12), I10 KESt (20.14), IBKR-Flex-Import geprüft (20.8.1).
- **Übersprungen:** große Umbauten der übrigen Fenster (20.11) und Laden von Charts und Dialogen erst beim ersten Gebrauch (20.10), weil beides ohne Bildschirm nicht sicher ist. I4 (Beschriftungen nicht über Kerzen, mehr Datumsmarken) ebenfalls.

## Tests
Neu in der CI: Version stimmt in `version.json` und im Skript, die Versionsnotiz und der Eintrag "Neuigkeiten" der Version existieren.

## Noch offen / von David zu prüfen
Siehe die Abschnitte "Prüfen (David)" in den Notizen 20.10, 20.11, 20.13 und 20.14. Der IBKR-Test am Montag nach 15:30 (Wiener Zeit) bleibt getrennt.
