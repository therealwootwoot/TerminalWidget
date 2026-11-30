# v13.0 – Stand an einem Tag und Ergebnis in einem Zeitraum

Auf der Seite **Rendite** der Portfolio-Analyse hat „Anzeigen:“ zwei neue Ansichten.
Direkt erreichbar mit den Befehlen **STICHTAG** und **ZEITRAUM** oder über das Menü Portfolio.

## Stand an einem Tag

Bestand, Kurs, Wert, Einstand, Gewinn und Anteil je Position, so wie das Depot am Abend dieses Tages war.

- Schlusskurs und Wechselkurs dieses Tages (am Wochenende der letzte Handelstag davor)
- Stück und Kurs in den Einheiten von damals, auch wenn es später einen Aktiensplit gab

## Ergebnis in einem Zeitraum

Zwischen zwei Tagen je Position: Wert Anfang, Käufe, Verkäufe, Dividenden, Wert Ende und Gewinn / Verlust.
Schnellauswahl: dieses Jahr, letztes Jahr, letzte 12 Monate, letzter Monat oder eigene Daten.

    Gewinn = Wert Ende − Wert Anfang − Käufe + Verkäufe + Dividenden

Die Prozentzahl bezieht sich auf Wert Anfang plus Käufe. Das ist **keine** zeitgewichtete Rendite
(die steht auf der Seite „Monate“) und kann davon abweichen.

## Grenzen

- Gerechnet wird nur mit Buchungen. Positionen, die nur im Portfolio stehen, fehlen.
- Fehlt für ein Wertpapier an einem der Tage ein Kurs (höchstens 10 Tage alt), ist es **ganz** aus der Summe genommen
  und wird unter der Tabelle genannt.
- Cash-Konto und Steuern sind nicht enthalten. Kein Ersatz für den Depotauszug des Brokers.
- Export (HTML / CSV) der Seite nimmt die gerade sichtbare Ansicht. Der Gesamtbericht enthält diese beiden Ansichten nicht.
- Außerdem: Textkorrektur in der Buchungsprüfung („gleiche Stückzahl“).
