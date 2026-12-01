# Terminal Widget 20.0

Erster Schritt des Umbaus "Handel" (Plan: Projekt-Dokument `claude/trading-window-plan.md`). Weiter ohne Orders und ohne Signale.

## Neu
- **Zeitraum-Umschalter** im Intraday-Fenster (neben "Replay ..."): Tag, Woche, Monat.
  - Woche: die letzten 5 Handelstage in 5-Minuten-Kerzen (nur reguläre Zeit), mit Tagestrennern. Linien: Wochenhoch/-tief und Vorwochenhoch/-tief.
  - Monat: die letzten 22 Tageskerzen. Linien: Monatshoch/-tief und Vormonatshoch/-tief.
  - Eigene Linien, Zonen und Notizen werden in jedem Zeitraum gezeichnet (Trendlinien nur im Tag).
  - Die Daten sind die schon geladenen (5-Minuten-Verlauf 1 Monat, Tageskerzen 3 Monate); sie kommen stündlich nach.
- Die Wochen- und Monatslinien stehen im Chart, noch nicht in der Marken-Tabelle und noch nicht als Alarm.

## Korrektur nach dem ersten Test
- Woche und Monat zeigten zuerst noch den Tag-Chart (Namensfehler: `$Slot` und `$slot` sind in PowerShell dieselbe Variable). Behoben.
- Die Knöpfe Tag / Woche / Monat erscheinen nur noch auf der Seite "Marken", wo der Chart ist.

## Nächste Schritte (20.1)
Freie Werte (auch außerhalb des Scanners), Umbenennung des Fensters in "Handel", Wochen-/Monatslinien als Alarm.

## Nicht getestet
Wie bei v19: Zeichnung und Schalter nicht auf Windows von Hand geprüft. Die Berechnung hat Tests.
