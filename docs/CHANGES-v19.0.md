# Terminal Widget 19.0

Branch `v19.0`, ein PR. Alles Intraday bleibt zum Lernen: keine Orders, keine Signale.

## Neu
- **Kursmarken:** Intraday-Fenster > Marken > "Marke +". Arten: Linie, Zone, Trendlinie (zwei Zeitpunkte), Notiz. Marken je Wert, mit Name und optionalem Alarm (Haken in der Tabelle). Im Chart gezeichnet; Zonen alarmieren an beiden Kanten, Trendlinien am aktuellen Linienwert. "Marke löschen" entfernt die markierte Zeile.
- **Neue Alarme:** relatives Volumen ab einer Schwelle (Standard 2,0; 0 = aus) und Vorwarnung bei 80 % des Tagesverlustlimits (nur Banner). VWAP-Durchbruch und Ausbruch aus der Eröffnungsspanne gab es schon: Haken "Alarm" in der Tabelle. Einstellungen: Knopf "Alarme ...".
- **Auswertung:** Journal > "Auswertung ...": Wochenrückblick, Regelverstöße (kein Stop, kein Risikobetrag, Chance/Risiko unter dem Minimum, nach erreichtem Tagesverlustlimit eröffnet), Aufteilung nach Instrument, Richtung und Wochentag (Uhrzeit und Setup stehen schon im Journal).
- **Archiv und Replay:** Das Widget speichert die 5-Minuten-Kerzen der Scanner-Werte lokal (`archive-<SYMBOL>.json` im Datenordner, 90 Tage). Knopf "Replay ..." im Intraday-Fenster: Tag wählen, kerzenweise abspielen (1, 2, 5 oder 10 Kerzen pro Sekunde), Long/Short eröffnen und schließen. Replay-Trades stehen getrennt in `intraday-replay.json` und zählen nicht zu Übung oder echt. Es sind nie spätere Kerzen sichtbar oder in den Werten.
- **Intraday-Fenster:** Ausgangswerte im Replay (Vortag, Pivot, Vorwoche) kommen aus den Tagesdaten der Sitzung; ohne geladene Tagesdaten fehlen sie.

## Tempo und Stabilität
- Hänger-Wächter: Wenn die Oberfläche länger als 2,5 s blockiert, schreibt das Widget "UI-Stall: ... ms" ins `widget.log`.
- Layout wird beim Anwenden des Designs angehalten.
- News-Quellen mit HTTP 403 (z. B. finanzen.ch) werden wie bei 429 pausiert (2 Minuten, dann länger bis 1 Stunde) und füllen das Log nicht mehr.
- Messwerte vom Arbeits-PC: Projekt-Dokument `claude/v19-etappe1-messwerte.md`.

## IBKR
- `tools\IbkrConnectionTest.ps1` (nur privater PC, nur lesen): prüft das Client Portal Gateway (HTTP) und die Socket-Ports von IB Gateway/TWS. Anleitung: [docs/IBKR-Verbindungstest.md](IBKR-Verbindungstest.md). Im Widget ist **nichts** von IBKR eingebaut (Etappe 4 wartet auf dein Ergebnis).

## CI
- Kurzer Bildschirmfoto-Lauf (`TW_SMOKE_SHORT=1`): Hauptfenster-Stile, Ticker-Analyse, Dashboard, Intraday-Fenster. Der lange Klicktest bleibt aus.

## Nicht getestet
Nichts davon wurde auf Windows von Hand geprüft. Die Logik ist mit Pester-Tests abgedeckt; Fenster und Zeichnung zeigt erst die CI und dein Bildschirm.
