# v20.8.1 – IBKR-Import geprüft (2026-12-05)

## Neu
- Flex-Bericht mit einem Kontoauszug **pro Tag**: offene Positionen kommen nur vom neuesten Tag (vorher wurde die Position je Tag doppelt gezählt).
- Devisenzeilen (z. B. EUR.USD) werden nicht gebucht, sondern im Vorschaubericht als "Devisen (nur Umrechnung)" gezählt.
- Test-Skript `tools\IbkrConnectionTest.ps1`: Zertifikatsprüfung auf PowerShell 5.1 korrigiert, "frozen"-Daten werden als solche gemeldet.

## Geprüft am echten Bericht (Konto und Name nicht im Repository)
5 Käufe/Verkäufe in USD mit Gebühr in USD, 2 Einzahlungen, 1 Position; ISIN und `tradeID` werden für die Doppelterkennung genutzt (Kennung `T<tradeID>`).

## Nicht getestet
Nur CI (Pester, Windows). Nicht von Hand auf Windows.
