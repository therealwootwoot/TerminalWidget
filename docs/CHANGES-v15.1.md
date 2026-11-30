# TerminalWidget 15.1 - Fehler aus dem gemeinsamen Test

## Behoben
- **Dashboard, Rendite je Monat:** blieb leer, wenn ein Tag eine fehlende Zahl enthielt. Wenige Monate stehen jetzt links mit breiteren Balken.
- **Dashboard, linker Rand:** Die Karten wurden links abgeschnitten (die Zeichenfläche war ein paar Pixel zu breit).
- **Dashboard:** Ein fehlerhafter Block hält die anderen nicht mehr auf, er zeigt einen kurzen Hinweis.
- **Analyse, Risiko:** Benchmark-Werte "1.00" jetzt "1,00". Tabelle breiter und höher, nichts mehr abgeschnitten. Korrelation mit fester Spaltenbreite, ohne Auswahlpfeil.
- **Chart:** Unterstützung / Widerstand stehen links auf einem Hintergrund (nicht mehr über den Kerzen und neben dem Kursetikett). Die Markierung 50/200 bleibt im Chart und hat einen Hintergrund. Mehr Datumsangaben auf der Zeitachse (je nach Breite 3 bis 10).
- **News:** Quellenspalte breiter.

## Neu
- **Doppelte Buchung:** Beim Buchen fragt das Widget nach, wenn es schon eine ähnliche Buchung gibt (gleicher Ticker, gleiche Art, gleiche Stückzahl, Kurs +-3 %, innerhalb von 31 Tagen).
- **Stückzahlen prüfen:** Nach Buchen oder Speichern im Portfolio-Editor erscheint ein Hinweis, wenn Portfolio und Buchungen verschiedene Stückzahlen ergeben.
- **Dashboard:** Befunde der Buchungsprüfung stehen oben im Depotwert-Block (Klick öffnet die Prüfung).
- **Analyse, Rendite:** Weichen Portfolio und Buchungen ab, zeigt die Spalte Stück beide Zahlen in Warnfarbe.
- **Kurze Verläufe:** Jahreswerte (Rendite p.a., Volatilität, Sharpe, Sortino) zeigen unter 3 Monaten "zu kurz" statt irreführender Zahlen.
- **Farben:** Die 5-Tage-Linien im Dashboard und im Kurzblick sind neutral (blau). Der große Chart nennt seine 5-Tage-Veränderung, damit klar ist, warum er rot oder grün ist.
