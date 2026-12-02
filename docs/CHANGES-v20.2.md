# v20.2 – Einheitliche Oberfläche (Etappe 8, erster Teil)

Etappe 8 aus 19.0: erst gemeinsame Regeln, dann die Fenster. Die Regeln stehen in [UI-Regeln.md](UI-Regeln.md).

## Neu
- **Gemeinsame Regeln** für Abstände, Größen, Schriftstufen und Knopf-Rollen (`Get-UiRules`, `Set-UiButtonRole`, `Set-UiBanner`).
- **Fenster Handel:** Reiter links, Zeitraum-Schalter Tag / Woche / Monat rechts als Umschalter, 12 px Rand und 8 px Abstände überall; der Warnbalken schiebt die Seiten nur nach unten, solange er sichtbar ist (vorher blieb ein leerer Streifen); Statuszeile in kleiner Schrift.
- **Seiten im Handel:** Risikorechner, Journal, Scanner, Lernen und Marken im 4-px-Raster; Hauptknöpfe (Ins Journal, Neuer Eintrag, Checkliste speichern) in der Akzentfarbe.
- **Dialoge** (Neue Marke, Alarme, Werte hinzufügen, Gebühren, Journaleintrag, CSV-Import, Auswertung, Replay): gleiche Zeilenhöhe, Beschriftung mittig zur Eingabe, Hauptknopf in Akzent. Replay: eine Knopfzeile mit gleichen Abständen; Chart passt sich der Fenstergröße an.
- **Dialogtitel und Einstellungsseiten** nutzen dieselbe Titelschrift.

## Korrekturen
- Text auf Akzent-Knöpfen war die Kopfzeilenfarbe; in hellen Designs konnte er schlecht lesbar sein. Jetzt überall die Kontrastfarbe des Akzents (21 Stellen, u. a. Anheften, Import, Einstellungen).
- Warnbalken "Tagesverlustlimit nähert sich": weiße Schrift auf Gelb war kaum lesbar; jetzt dunkle Schrift.
- Farbregeln: Schriftfarbe der Farbfelder nach Kontrast statt nach Helligkeit.

## Nicht geändert
Hauptfenster, Charts und Menüs behalten ihre Maße, bis Bildschirmfotos vom echten Bildschirm vorliegen.

## Nicht getestet
Wie bisher nur Syntaxprüfung, Pester und CI, nicht von Hand auf Windows.
