# v20.14 – Steuer-Schätzung (KESt) (2026-12-05)

Idee I10, bisher dreimal zurückgestellt, jetzt gebaut.

## Neu
Portfolio > **Steuer-Schätzung (KESt) ...**: Jahr wählen, dann zeigt ein Fenster (zum Kopieren) die Schätzung der österreichischen Kapitalertragsteuer:
- **Veräußerungen**: Gewinne, Verluste, Saldo, je Wertpapier. Verkaufsgebühren sind in Österreich nicht abzugsfähig und werden dazugerechnet.
- **Dividenden**: brutto, gezahlte Quellensteuer, anrechenbarer Teil (bis 15 % der Dividende), Rest zum Zurückfordern beim Quellenstaat.
- **Ergebnis**: Verlustausgleich (Verluste dürfen auch mit Dividenden verrechnet werden, kein Vortrag), KESt 27,5 %, minus anrechenbare Quellensteuer, geschätzte Nachzahlung.
Die Zahlen sind für Depots ohne KESt-Abzug gedacht (z. B. IBKR, Beilage E1kv der Steuererklärung). Rechenkern: `Get-KestEstimate` und `Format-KestReport` (core\07-Report.ps1), Grundlage ist der Jahresreport (Durchschnittskosten, Wechselkurs am Buchungstag).

## Grenzen (bewusst)
Keine Steuerberatung. Kaufgebühren stecken noch im Einstand (Schätzung etwas zu niedrig). Keine Kennzahlen-Nummern der Steuererklärung, keine Unterscheidung nach Land oder Fonds-Meldung. Der Satz 27,5 % und die 15 % Anrechnung sind im Code fest.

## Fehler behoben
Analyse > Dividenden zeigte bei "Erhalten (gebucht)" immer 0, weil das falsche Feld des Jahresreports gelesen wurde (`$rep.DividendsGross` statt `$rep.Totals.DividendsGross`).

## Prüfen (David)
Die Schätzung für 2026 ansehen und mit dem eigenen Gefühl vergleichen. Dividenden-Seite: "Erhalten" jetzt mit Zahl.

## Nicht getestet
CI (Pester mit Rechenbeispielen); nicht von Hand auf Windows.
