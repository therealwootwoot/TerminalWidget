# v20.5 – Erklärungen beim Darüberfahren im Fenster Handel (2026-12-02)

Fährst du im Fenster **Handel (Lernen)** mit der Maus über ein Bedienelement, erscheint eine kurze Erklärung (Deutsch oder Englisch nach der Sprache des Widgets). Sie folgt der Einstellung für Erklärungen (aus / kurz / lang).

| Wo | Was erklärt wird |
|---|---|
| Kopfzeile | Die fünf Reiter, Replay, Tag / Woche / Monat, die Kerzengröße der Woche, Warnbalken und Statuszeile |
| Marken | Symbolliste (mit Hinweis auf den Rechtsklick), Eingabefeld, alle Knöpfe, Eröffnungsspanne, die Spaltenköpfe und **jede Zeile der Tabelle**: wie Vortageshoch, Pivot P/R1/R2/S1/S2, Vorwoche, Monat, Vorbörse, Eröffnungsspanne, VWAP usw. berechnet werden und warum laufende Hochs keinen Alarm haben |
| Risikorechner | Jedes Feld und seine Beschriftung (z. B. Kleinste Stückelung, Multiplikator, Tickwert, Maximales Risiko, Mindest-Chance/Risiko), die Knöpfe, Ergebnis, Warnungen und Checkliste |
| Scanner | Spaltenköpfe (Gap, Rel. Volumen, Abstand VWAP, Kursalter …), Alarm-Haken, Quellentest, Alarmliste; Doppelklick-Hinweis |
| Journal | Auswahl Übung/echt, alle Knöpfe, alle Spaltenköpfe (R, Ergebnis …), Zusammenfassung (Trefferquote, Ø R, Drawdown), Setup- und Stundentabelle, Ergebniskurve |
| Lernen | Checkliste und Speichern |
| Replay | Alle Auswahllisten und Knöpfe (Start, Schritt, Anfang, Long, Short, Schließen) und die Statistik |

Technik: alle Texte stehen in einer Tabelle (`Get-IntraTipTable` in ui\12k-IntradayTrade.ps1). Pester prüft, dass jede Erklärung zweisprachig ist, jede Zeile der Markentabelle und jedes Feld des Rechners eine hat und kein Schlüssel fehlt. Am Layout hat sich nichts geändert.

## Nicht getestet
Nur Syntaxprüfung, Pester und CI, nicht von Hand auf Windows.
