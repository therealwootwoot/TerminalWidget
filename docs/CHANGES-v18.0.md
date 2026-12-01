# TerminalWidget 18.0 – Intraday (Lernen)

Neues eigenes Fenster zum **Lernen** von Intraday-Handel: Menü *Extras > Intraday (Lernen) ...* oder Befehl `INTRA`. Es platziert keine Orders, gibt keine Kauf- oder Verkaufssignale und kann bei keinem Broker etwas sperren. Der restliche Funktionsumfang bleibt wie er ist.

## Seiten
- **Marken:** eigene Liste mit bis zu 10 Werten. Vortag (Hoch, Tief, Schluss), klassische Pivots, Vorwoche, Pre-Market (wenn die Quelle Kerzen liefert), Eröffnungsspanne (5 / 15 / 30 Minuten), VWAP, Tageswerte. Tabelle mit Abstand zum Kurs und Chart mit 5-Minuten-Kerzen (Börsenzeit).
- **Risikorechner:** CFD, Aktie / ETF, Option (nur Kauf, Prämie selbst eintragen), Future (Tickgröße und Tickwert selbst eintragen). Vorschlag für die Menge aus maximalem Risiko (Betrag oder % einer eingetippten Kontogröße), Chance/Risiko vor und nach Kosten, Break-even, Margin. Warnungen (kein Stop, falsche Seite, Risiko zu hoch, Chance/Risiko zu niedrig, Margin über Konto, Tagesverlustlimit). Warnungen sperren nichts. Checkliste (wird nicht gespeichert).
- **Scanner:** Tagesveränderung, Gap, relatives Volumen, Abstand zum VWAP. Alarme, wenn der Kurs eine angehakte Marke erreicht: nur bei offenem Fenster, je Marke einmal am Tag, mit Benachrichtigung und Ton (richtet sich nach den Benachrichtigungs-Einstellungen und Ruhezeiten, kein Handy-Push).
- **Journal:** Übung und echt getrennt. Einträge aus dem Rechner oder von Hand, Kosten und Ergebnis werden berechnet und lassen sich überschreiben. Trefferquote, Ø R, nach Setup und Stunde, Kurve und größter Drawdown. Banner beim Erreichen des Tagesverlustlimits.
- **Lernen:** Begriffe erklärt, Checkliste bearbeiten.

## Gebühren (geprüft am 01.12.2026, im Fenster änderbar)
Profile für Trading 212 (CFD, Invest) und IBKR (CFD, Aktien Fixed / Tiered für USA und DE/AT, US-Optionen, US-Futures) sowie "manuell". Quellen: Hilfeseiten von Trading 212 und Preisseiten von IBKR; Börsen- und Drittgebühren sind nicht überall enthalten (siehe Hinweis je Profil). Nicht berücksichtigt: Steuern, Übernachtzinsen, schlechtere Ausführung.

## Daten und Grenzen
- Quelle sind dieselben Yahoo-Chartdaten wie im Rest des Widgets: Kurse des **Basiswerts**, nicht die CFD-Kurse von Trading 212. Preise deines Brokers in den Rechner eintragen.
- Abruf alle 30 Sekunden, nur bei offenem Fenster; Tages- und Verlaufsdaten etwa stündlich. Bei zu vielen Anfragen pausiert der Abruf.
- Andere Quellen: TradingView untersagt laut Nutzungsbedingungen automatisches Auslesen; für Google Finance wurde keine offizielle API gefunden. Börsenseiten wurden nicht einzeln geprüft, die Nutzungsbedingungen von Yahoo ebenfalls nicht.
- **Verzögerung je Markt ist noch nicht gemessen.** Dafür: Scanner-Seite > *Quellentest speichern ...* während der Handelszeit. Die Datei `intraday-sources.log` liegt im Datenordner.
- Ohne brauchbares Volumen zeigen VWAP und relatives Volumen "-".
- Keine Live-Optionspreise, keine Optionskombinationen, kein Nachspielen vergangener Tage.

## Neue Dateien im Datenordner
`intraday.json` (Einstellungen) und `intraday-journal.json` (Journal), beide in Sicherung und Export enthalten.

## Außerdem
- Chart: SMA / EMA, RSI, MACD und Bollinger beginnen jetzt am linken Rand (Vorlaufdaten; eine zusätzliche Anfrage je Wert und Zeitraum, höchstens stündlich). Nur wenn die Quelle die früheren Kerzen liefert.

## Nicht enthalten
- **CSV-Import ins Journal** (Trading 212 CFD, IBKR): ohne echte Beispieldateien nicht gebaut, weil er sich nicht prüfen ließe.
- **Ruckler beim Start** (8–11 s): Ursache offen, dafür braucht es neue `startup-times.log` und `widget.log`.

## Nicht an echten Daten / am echten Bildschirm geprüft
Automatisch getestet wird unter Windows mit erfundenen Kursdaten. Echte Intraday-Antworten, Ton und Benachrichtigung hat noch niemand am PC geprüft.
