# v20.13 – Depotübertrag, Datenfehler behoben, Hinweis zur Zweitkopie (2026-12-05)

## Neu
- **Depotübertrag** (Idee I5, zweiter Teil): Portfolio > "Position in anderes Depot übertragen ...". Alle Buchungen (Käufe, Verkäufe, Dividenden) und die offene Position eines Wertpapiers wandern ins gewählte Depot. Kurse, Daten und Gebühren bleiben, der Einstand bleibt also erhalten; die Notiz bekommt "Übertrag von <Depot>". Hat das Zieldepot das Wertpapier schon, werden Stückzahl und Durchschnittskurs zusammengeführt (bei anderer Währung nur die Buchungen, mit Hinweis). Vorher entsteht ein Backup; das Ziel wird zuerst geschrieben, dann erst die Quelle. Rechenkern: `Move-TickerBetweenDepots` (core\06-Portfolio.ps1), mit Tests.
- **Zweitkopie (Idee I8)**: Der HEALTH-Text sagt deutlicher, dass die Daten ohne Zweitkopie nur auf diesem PC liegen.

## Fehler behoben
- `Read-TransactionsData` las das Feld `MarketPrice` (Marktkurs beim **Mitarbeiterkauf**, seit 15.2) nicht mit ein. Nach einem Neustart fehlte der Rabatt, und beim nächsten Speichern wurde das Feld aus `transactions.json` gelöscht. Jetzt wird es gelesen. **Bereits verlorene Marktkurse** kommen nicht zurück: Käufe im Verlauf per Rechtsklick > "Als Mitarbeiterkauf markieren ..." erneut markieren (das Backup vor dem ersten Speichern nach dem Update ist der Weg zurück, falls ein älteres Backup die Werte noch hat).

## Prüfen (David)
Mitarbeiterkauf (z. B. ABBN) im Verlauf ansehen: Marktkurs noch da? Depotübertrag mit einem Testwert zwischen zwei Depots ausprobieren.

## Nicht getestet
CI (Pester) für den Rechenkern; der Dialog nicht von Hand auf Windows.
