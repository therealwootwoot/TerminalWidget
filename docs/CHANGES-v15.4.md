# TerminalWidget 15.4 - Zahlen, denen man trauen kann

- **Dashboard-Zeiträume:** Die große Zahl ist jetzt die zeitgewichtete Rendite (Käufe und Verkäufe herausgerechnet, vergleichbar mit dem Index). Darunter der Betrag in Euro und der Abstand zum Index in Prozentpunkten.
- **"Gesamt" heißt jetzt "Buchgewinn"** (es war immer nur der offene Gewinn). Darunter stehen realisierte Gewinne, Dividenden und der Rabatt, sobald es sie gibt.
- **Cash-Konto:** Käufe, Verkäufe und Dividenden buchen nicht mehr automatisch ab. Der Kontostand kommt aus Ein- und Auszahlungen, Zinsen und Gebühren. Wer das alte Verhalten will: Haken "Käufe / Verkäufe abbuchen" im Cash-Fenster. Ein leeres Cash-Konto wird in der Kopfzeile nicht mehr gezeigt.
- **Tageswerte:** Das Widget speichert den Depotwert einmal pro Tag (snapshots.json im Depot-Ordner), wenn alle Kurse aktuell sind. Tage ohne gespeicherten Wert werden aus Schlusskursen und Buchungen nachgerechnet und so markiert.
- **Noch nicht gebaut:** Buchungsart "Depotübertrag" (siehe 17.0, offene Punkte).
