# IBKR-Verbindungstest (v19.0, Etappe 3)

Nur für den **privaten PC**. Der Test liest nur: keine Orders, keine Passwörter im Skript, keine Änderung am Widget. Du musst dafür nichts abonnieren.

## Was du brauchst
1. Dein IBKR-Konto (Live) mit Anmeldung im Browser.
2. **Weg A (HTTP):** Das Client Portal Gateway von IBKR (ZIP, braucht Java). Entpacken, im Ordner `bin\run.bat root\conf.yaml` starten, dann im Browser `https://localhost:5000` öffnen und anmelden (Zertifikatswarnung bestätigen).
3. **Weg B (Socket):** IB Gateway oder TWS starten und anmelden. In den Einstellungen unter API den Socket-Zugriff erlauben und 127.0.0.1 als vertrauenswürdig eintragen. Üblich sind die Ports 4001 (Gateway live), 4002 (Gateway Paper), 7496 (TWS live), 7497 (TWS Paper).

Es genügt, einen Weg zu starten; der Test prüft beide und meldet, was geht. Genaue Schritte und Voraussetzungen bitte bei IBKR nachlesen (Campus: "Launching and Authenticating the Gateway").

## Ausführen
```
powershell -ExecutionPolicy Bypass -File .\tools\IbkrConnectionTest.ps1 -Symbol AAPL
```
Das Ergebnis steht auf dem Bildschirm und in `tools\ibkr-test-result.txt`. Schick mir die Datei.

## Wie du das Ergebnis liest
- **Datentyp R** = Echtzeit, **D** = verzögert, **Z** = eingefroren, leer = kein Datenabo für dieses Symbol.
- Ohne Datenabo sind verzögerte Daten möglich; ob dein Konto sie ohne Kosten bekommt, zeigt genau dieser Test.
- Weg B beweist nur, dass der API-Port antwortet. Kurse über den Socket bräuchten IBKRs C#-Bibliothek; das ist hier nicht Teil des Tests.

## Danach
Du entscheidest über Weg, Abo und Etappe 4 (IBKR-Kurse im Widget). Bis dahin ist nichts im Widget verändert und nichts zu abonnieren.
