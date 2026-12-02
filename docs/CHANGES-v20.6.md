# v20.6 – Swing-Modus (2026-12-02)

Zweiter Schritt aus "größere Verbesserungen". Plan: `claude/swing-mode-plan.md`.

## Neu
| Wo | Was |
|---|---|
| Journaleintrag | Feld `Swing` (Haken "Swing-Trade" im Eintragsdialog). Alte Einträge bleiben Intraday |
| Risikorechner | Haken "Swing (mehrere Tage)"; "Ins Journal" übernimmt ihn |
| Journal | Auswahl jetzt Übungs-Trades, Echte Trades, Swing (Übung), Swing (echt). Jede Auswahl hat ihre eigene Statistik, Kurve und Tabellen. Bei Swing zeigt die Zusammenfassung die Ø Haltedauer (gesamt, Gewinner, Verlierer), die zweite Tabelle gruppiert nach Haltedauer (0-1, 2-5, 6-10, 11-20, 21+ Tage) statt nach Stunde, offene Trades zeigen die Tage seit Einstieg |
| Auswertung | Wochenrückblick, Regelverstöße und Aufteilungen getrennt nach Intraday und Swing; bei Swing zusätzlich Haltedauer und offene Swing-Trades. "Nach Tagesverlustlimit eröffnet" gilt nur für Intraday |
| Hinweisbalken | Einmal pro Stunde werden die Tageskerzen der offenen Swing-Trades geladen (höchstens 20 Werte). Liegt der letzte abgeschlossene Tagesschluss auf oder hinter Stop oder Ziel, erscheint oben ein Hinweis. Keine Live-Alarme, keine Orders. Optionen werden nicht geprüft (Stop und Ziel sind dort Prämien) |

## Getrennt von Intraday
Swing-Trades zählen nicht in die Intraday-Statistik, das Tagesverlustlimit, die Regelverstöße und den Wochenrückblick von Intraday (und umgekehrt).

## Rechenkern (`core\13-Trading.ps1`)
`Get-JournalStats`, `Get-JournalDayResult`, `Get-JournalRuleBreaks`, `Get-JournalWeek`, `Get-JournalSplits` haben `-Swing` (Standard: nur Intraday). Neu: `Get-JournalHoldDays`, `Get-SwingHoldBucket`, `Get-SwingStats`, `Get-SwingCloseCutoff`, `Get-SwingCheck`, mit Pester-Tests.

## Nicht getestet
Syntaxprüfung, Pester und CI; nicht von Hand auf Windows.
