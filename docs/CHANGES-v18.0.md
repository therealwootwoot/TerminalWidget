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

## CSV-Import ins Journal
*Journal > CSV importieren ...* liest den CFD-Export von Trading 212 und eine IBKR **Activity Flex Query** (Abschnitt Trades, Detailstufe Executions, CSV, Datum `yyyyMMdd`). Vor dem Speichern zeigt eine Vorschau alle Trades; schon importierte werden nicht doppelt gespeichert, ähnliche von Hand eingetragene sind abgewählt. Importiert werden nur abgeschlossene Trades, immer als **echt** (auch wenn die Datei aus einem Demo-/Paper-Konto stammt). Vor dem Import wird eine Sicherung angelegt. Kontonummern werden nicht gelesen. Einen Stop übernimmt der Import nicht, deshalb gibt es ohne Nachtragen kein R.

- **Trading 212:** je "Closed position" ein Eintrag; Ergebnis = "Total result" (inkl. FX-Gebühr, Übernachtzinsen, Dividendenanpassung). Zeiten werden von UTC in die PC-Zeit umgerechnet. Geprüft mit einem echten Export (USD-Konto, nur USD-Werte). Andere Währungen sind nicht an echten Daten geprüft.
- **IBKR:** je Schließ-Order ein Eintrag, Zuordnung der Käufe nach FIFO, Ergebnis = IBKRs "FifoPnlRealized" mal Wechselkurs zur Basiswährung (in der Vorschau wählen). Währungstausch-Zeilen werden ignoriert. Zeitzone wählbar, Standard New York (bei einem Kauf mit der IBKR-App verglichen, Winterzeit). **Verkäufe, Short, Optionen und Futures sind nur mit erfundenen Daten geprüft**, weil die Beispieldatei nur einen Kauf enthielt.

## Neue Dateien im Datenordner
`intraday.json` (Einstellungen) und `intraday-journal.json` (Journal), beide in Sicherung und Export enthalten.

## Außerdem
- Chart: SMA / EMA, RSI, MACD und Bollinger beginnen jetzt am linken Rand (Vorlaufdaten; eine zusätzliche Anfrage je Wert und Zeitraum, höchstens stündlich). Nur wenn die Quelle die früheren Kerzen liefert.

## Nicht enthalten
- **Ruckler beim Start** (8–11 s): Ursache offen, dafür braucht es neue `startup-times.log` und `widget.log`.

## Nicht an echten Daten / am echten Bildschirm geprüft
Automatisch getestet wird unter Windows mit erfundenen Kursdaten. Echte Intraday-Antworten, Ton und Benachrichtigung hat noch niemand am PC geprüft.
