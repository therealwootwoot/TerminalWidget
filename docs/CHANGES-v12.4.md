# Version 12.4: Analyseseite „Trades“

Neue Seite in der Portfolio-Analyse (Knopf **Trades** oder Befehl **TRADES**): alle Verkäufe aller Jahre auf einen Blick.

## Kennzahlen
- **Trefferquote**: Anteil der Verkäufe mit Gewinn
- **Ø Gewinn / Ø Verlust** und **Profitfaktor** (Summe der Gewinne geteilt durch Summe der Verluste)
- **Ø Haltedauer** getrennt nach Gewinnern und Verlierern
- Bester und schwächster Verkauf

## Tabelle
Je Verkauf: Erstkauf, gehaltene Tage (Spalte „Tage“), Verkaufskurs, Verkaufswert, Einstand, G/V in Betrag und Prozent sowie **Kurs seit Verkauf** (wie sich der Kurs nach deinem Verkauf entwickelt hat). Filter nach Jahr, Sortierung nach Datum, Ergebnis oder Haltedauer. Die Tabelle steht auch im **Gesamtbericht (HTML)**.

## So wird gerechnet
- **G/V** ist identisch mit dem Jahresreport: Durchschnittskosten, Wechselkurs am Buchungstag, Gebühren enthalten.
- Die **Haltedauer** zählt die ältesten Stücke zuerst, bei mehreren Käufen gewichtet nach Stückzahl.
- **Kurs seit Verkauf** vergleicht den heutigen Kurs mit deinem Verkaufskurs in der Handelswährung (Splits berücksichtigt). Er bleibt leer, wenn kein Kurs in dieser Währung vorliegt.
- Zeilen mit **~** nutzen den heutigen statt des historischen Wechselkurses, weil der Kursverlauf fehlte.
- Der Privat-Modus (F9) blendet Stückzahlen und Beträge aus, Prozentwerte und Kurse je Stück bleiben.

Das ist eine Auswertung deiner Buchungen, keine Anlageberatung und keine Steuerrechnung.
