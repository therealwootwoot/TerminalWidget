# Version 12.2: IBKR-Import (nur lesen)

Das Widget holt einen **Flex-Bericht** von Interactive Brokers und bucht Trades und Dividenden in ein **eigenes IBKR-Depot**. Deine anderen Depots bleiben unverändert. Es gibt keine Order-Funktion: Die Schnittstelle liefert nur Berichte.

## Öffnen
Menü **Portfolio > IBKR-Import (nur lesen)** oder Befehl **IBKR**.

## Einmal einrichten (IBKR Client Portal)
Menünamen können je nach Oberfläche leicht abweichen. Dieselbe Anleitung steht im Fenster unter **Anleitung**.

1. **Performance & Reports > Flex Queries** öffnen.
2. Bei **Activity Flex Query** auf **+** klicken, Name z. B. TerminalWidget.
3. Abschnitte hinzufügen und jeweils alle Felder auswählen: Account Information, Trades (Executions), Cash Transactions (Dividenden, Payment in Lieu, Quellensteuer, Ein-/Auszahlungen, Zinsen, Gebühren; Detail), Open Positions (Summary).
4. Format **XML**, Zeitraum **Last 365 Calendar Days**, Datumsformat **yyyyMMdd**.
5. Speichern und die **Query-ID** notieren.
6. **Flex Web Service** einschalten und einen **Token** erzeugen. Eine längere Gültigkeit wählen (höchstens 1 Jahr).
7. Query-ID und Token im Widget eintragen, **Abrufen**.

## Was übernommen wird
- Käufe und Verkäufe von **Aktien, ETFs und Fonds** mit Gebühren und Steuern. Stornierte Trades fallen weg.
- **Dividenden** brutto, die Quellensteuer desselben Tages als Abzug.
- Auf Wunsch (Häkchen **Cash mitführen**): Ein-/Auszahlungen, Zinsen, Gebühren. Der Saldo stimmt nur, wenn die ganze Kontohistorie importiert ist; Währungstausch wird nicht übernommen.
- **Positionen wie bei IBKR** (vorausgewählt): Stück und Einstand kommen aus dem Bericht. Nur bei einem Bericht, der mindestens so neu ist wie die neueste Buchung im IBKR-Depot.
- Nach dem Import zeigt ein **Abgleich**, bei welchen Werten die Buchungen nicht zum IBKR-Bestand passen.

**Nicht** übernommen: Optionen, Futures, Devisen, Anleihen, Kapitalmaßnahmen (außer Splits, die das Widget wie bisher selbst berücksichtigt). Ausgelassene Zeilen werden gezählt.

## Vor dem Importieren prüfen
- Die **Vorschau** zeigt jede Zeile; ohne **Importieren** wird nichts gebucht. Vorher entsteht ein Backup.
- Das **Symbol** wird aus der Börse abgeleitet (z. B. IBIS = .DE). Unbekannte Börsen werden über die ISIN gesucht; sonst Symbol selbst eintragen (Zelle anklicken, F2). Deine Wahl wird gemerkt.
- Erneutes Importieren bucht nichts doppelt: Die IBKR-Nummer steht in der Notiz jeder Buchung. **Diese Notiz nicht löschen.**

## Ältere Jahre
Ein Bericht umfasst höchstens 365 Tage. Für Älteres die Query im Client Portal mit eigenem Zeitraum ausführen, als XML speichern und mit **XML-Datei laden** importieren.

## Token und Sicherheit
- Den Token nur ins Widget eintragen und niemandem schicken.
- Gespeichert wird er mit der Windows-Verschlüsselung (nur dein Windows-Konto), abschaltbar; **Token löschen** entfernt ihn. Ungültig machen kannst du ihn im Client Portal.
- Er geht nur an `ndcdyn.interactivebrokers.com`. Im Protokoll wird er ausgeblendet; der Diagnosebericht enthält weder Token noch Query-ID.
- Der Bericht ist nicht live; heutige Trades erscheinen meist erst später.

## Grenzen des Tests
Geprüft wurde mit selbst erstellten Beispielberichten auf Windows-Testrechnern. **Mit einem echten IBKR-Konto wurde noch nichts getestet.** Bitte nach dem ersten Import Stückzahlen, Einstand und Dividenden mit IBKR vergleichen.
