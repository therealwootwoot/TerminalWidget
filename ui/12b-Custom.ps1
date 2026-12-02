# TerminalWidget UI part 12b (Customization, V7.8) - dot-sourced by TerminalWidget.ps1 in order, same scope as the main script.
# Keep UTF-8 with BOM.

# English texts of the v7.8 - 8.0 additions (existing entries of the main table win)
foreach ($pair in @(
    @('Farbregel:', 'Colour rule:'),
    @('Zielkurs', 'Target price'),
    @('Eigener Zielkurs in', 'Your target price in'),
    @('(leer = entfernen)', '(empty = remove)'),
    @('Abstand vom aktuellen Kurs bis zum eigenen Zielkurs', 'Distance from the current price to your target'),
    @('Abstand zum nächsten aktiven Kurs-Alarm', 'Distance to the nearest active price alert'),
    @('Heutige Änderung deiner Position (heutiger Wechselkurs)', 'Today''s change of your position (today''s exchange rate)'),
    @('Heutige Änderung je Stück (keine Position)', 'Today''s change per share (no position)'),
    @('Alarm-Abstand', 'To alert'),
    @('Heute (Währung)', 'Today (currency)'),
    @('Farbregeln', 'Colour rules'),
    @('Die erste passende, eingeschaltete Regel färbt die Zeile (Watchlist und Portfolio). Farbe als #RRGGBB, Doppelklick öffnet die Farbwahl.', 'The first matching rule that is on colours the row (watchlist and portfolio). Colour as #RRGGBB, double-click opens the picker.'),
    @('An', 'On'),
    @('Zahl', 'Number'),
    @('Farbe', 'Colour'),
    @('Vergleich', 'Compare'),
    @('Neue Regel', 'New rule'),
    @('Vorlagen wiederherstellen', 'Restore ready-made'),
    @('Eigene Regel', 'My rule'),
    @('Zahl oder Farbe ungültig in Regel:', 'Invalid number or colour in rule:'),
    @('Tagesänderung %', 'Day change %'),
    @('Tagesänderung % (egal welche Richtung)', 'Day change % (either direction)'),
    @('Abstand zu Alarm / Zielkurs %', 'Distance to alert / target %'),
    @('RSI (1h)', 'RSI (1h)'),
    @('Gewinn / Verlust zum Einstand %', 'Gain / loss on cost %'),
    @('Abstand zum 52W-Hoch %', 'Distance to 52W high %'),
    @('Große Tagesbewegung', 'Big day move'),
    @('Nahe Alarm oder Zielkurs', 'Near alert or target'),
    @('RSI überkauft', 'RSI overbought'),
    @('RSI überverkauft', 'RSI oversold'),
    @('Position im Gewinn', 'Position in profit'),
    @('Position im Verlust', 'Position at a loss'),
    @('Eigenes Theme', 'Own theme'),
    @('Mein Theme', 'My theme'),
    @('Basis', 'Based on'),
    @('Bereich', 'Area'),
    @('Farbe (Klick = wählen)', 'Colour (click to pick)'),
    @('Kopfzeile', 'Header'),
    @('Hintergrund', 'Background'),
    @('Flächen', 'Panels'),
    @('Karten und Listen', 'Cards and lists'),
    @('Eingabefelder', 'Input fields'),
    @('Maus darüber', 'Hover'),
    @('Gitterlinien', 'Grid lines'),
    @('Rahmen', 'Borders'),
    @('Schrift', 'Text'),
    @('Schrift gedämpft', 'Muted text'),
    @('Akzent', 'Accent'),
    @('Hinweis', 'Note'),
    @('Gewinn- und Verlustfarben stellst du in den Einstellungen ein.', 'Gain and loss colours are set in the settings.'),
    @('Speichern und anwenden', 'Save and apply'),
    @('Exportieren ...', 'Export ...'),
    @('Was ist neu', 'What''s new'),
    @('Was ist neu (NEU) ...', 'What''s new (NEU) ...'),
    @('Version {0}', 'Version {0}'),
    @('Ansehen', 'Show'),
    @('Blick in der Taskleiste', 'Taskbar glance'),
    @('Linksklick auf das Tray-Symbol: Depotwert, größte Bewegungen, Alarme und Termine. Rechtsklick darin passt ihn an.', 'Left-click the tray icon: value, biggest moves, alerts and dates. Right-click inside it to customize.'),
    @('Neues Dashboard (F6)', 'New dashboard (F6)'),
    @('Ersetzt die alte Übersicht. Blöcke wählen, sortieren und in der Breite ändern über ''Anpassen''.', 'Replaces the old overview. Choose, reorder and resize blocks with ''Customize''.'),
    @('Kurschart je Position', 'Price chart per position'),
    @('Deine Käufe, Verkäufe, Dividenden und der Einstandskurs im Verlauf.', 'Your buys, sells, dividends and average cost over time.'),
    @('Analyse mit Seitenleiste', 'Analysis with sidebar'),
    @('Die Seiten sind nach Themen gruppiert. Rechtsklick auf die Leiste blendet Seiten aus.', 'Pages are grouped by topic. Right-click the sidebar to hide pages.'),
    @('Alarme als Karten', 'Alerts as cards'),
    @('Mit Abstand zum Auslöser. Per Rechtsklick geht es zurück zur Zeilenliste.', 'With the distance to the trigger. Right-click to return to the line list.'),
    @('Vergleich, Rekorde, Ansichten', 'Comparison, records, views'),
    @('Index-Vergleich je Zeitraum, beste und schwächste Tage, eigene Dashboard-Ansichten speichern.', 'Index comparison per period, best and worst days, save your own dashboard views.'),
    @('Ziele und Alarme im Chart', 'Targets and alerts in the chart'),
    @('Eigener Zielkurs und Kursalarme als Linien im Positionschart.', 'Own price target and price alerts as lines in the position chart.'),
    @('Zielkurs und Kursalarme zeigen', 'Show price target and price alerts'),
    @('Eigenen Zielkurs setzen ...', 'Set own price target ...'),
    @('Rekorde', 'Records'),
    @('zeitgew. {0:+0.0;-0.0;0.0}% · Index {1:+0.0;-0.0;0.0}%', 'time-w. {0:+0.0;-0.0;0.0}% · index {1:+0.0;-0.0;0.0}%'),
    @('Schwächster Tag', 'Worst day'),
    @('Bester Monat', 'Best month'),
    @('Schwächster Monat', 'Worst month'),
    @('Tage im Plus', 'Days up'),
    @('Aktuelle Serie', 'Current streak'),
    @('{0} Tage im Plus', '{0} days up'),
    @('{0} Tage im Minus', '{0} days down'),
    @('Ansichten', 'Views'),
    @('Anleger', 'Investor'),
    @('Aktuelle Ansicht speichern ...', 'Save the current view ...'),
    @('Ansicht speichern', 'Save view'),
    @('Name der Ansicht', 'Name of the view'),
    @('Eigene Ansicht löschen', 'Delete own view'),
    @('Vergleich mit dem Index zeigen', 'Compare with the index'),
    @('Als Karten anzeigen', 'Show as cards'),
    @('abgelaufen', 'expired'),
    @('jetzt', 'now'),
    @('Überblick', 'Overview'),
    @('Zusammensetzung', 'Composition'),
    @('Erträge', 'Income'),
    @('Diese Seite ausblenden', 'Hide this page'),
    @('Alle Seiten zeigen', 'Show all pages'),
    @('seit Beginn des Ausschnitts', 'since the start of the range'),
    @('Kursverlauf', 'Price chart'),
    @('Buchungen und Summen', 'Bookings and totals'),
    @('3 M', '3 M'),
    @('1 J', '1 Y'),
    @('3 J', '3 Y'),
    @('Alles', 'All'),
    @('Einstandslinie zeigen', 'Show the cost line'),
    @('Käufe, Verkäufe, Dividenden zeigen', 'Show buys, sells, dividends'),
    @('Dashboard', 'Dashboard'),
    @('Dashboard beim Start öffnen', 'Open the dashboard at start'),
    @('Dashboard (F6)', 'Dashboard (F6)'),
    @('Ergebnis nach Zeitraum', 'Result by period'),
    @('Diese Woche', 'This week'),
    @('Dieser Monat', 'This month'),
    @('Seit Jahresbeginn', 'Year to date'),
    @('12 Monate', '12 months'),
    @('Rendite je Monat', 'Return by month'),
    @('zeitgewichtet', 'time-weighted'),
    @('Beitrag im Zeitraum', 'Contribution in the period'),
    @('Gebuchte Dividenden', 'Booked dividends'),
    @('Risiko auf einen Blick', 'Risk at a glance'),
    @('Datenzustand', 'Data health'),
    @('Braucht Buchungen (Portfolio-Tab)', 'Needs bookings (Portfolio tab)'),
    @('Kursverläufe werden geladen ...', 'Loading price history ...'),
    @('Kein Kursverlauf verfügbar', 'No price history available'),
    @('Noch keine Dividenden gebucht', 'No dividends booked yet'),
    @('Vorjahr bis heute', 'Last year to this day'),
    @('Vorjahr gesamt', 'Last year in full'),
    @('Gegenüber Vorjahr', 'Against last year'),
    @('Größte Position', 'Largest position'),
    @('Größte 3 zusammen', 'Largest 3 together'),
    @('Wirksame Positionen', 'Effective positions'),
    @('{0:N1} von {1}', '{0:N1} of {1}'),
    @('Abstand zum Hoch', 'Below the high'),
    @('Buchungen: Fehler', 'Bookings: errors'),
    @('Buchungen: Warnungen', 'Bookings: warnings'),
    @('Positionen ohne frischen Kurs', 'Positions without a fresh price'),
    @('in Ordnung', 'fine'),
    @('nicht eingerichtet', 'not set up'),
    @('prüfen', 'check'),
    @('Breite: ein Drittel', 'Width: one third'),
    @('Breite: halb', 'Width: half'),
    @('Breite: zwei Drittel', 'Width: two thirds'),
    @('Breite: ganz', 'Width: full'),
    @('Weiter nach vorn', 'Move earlier'),
    @('Weiter nach hinten', 'Move later'),
    @('Blöcke', 'Blocks'),
    @('Standard wiederherstellen', 'Restore default'),
    @('Kurzblick', 'Glance'),
    @('Kurzblick an der Taskleiste (BLICK)', 'Glance next to the taskbar (BLICK)'),
    @('Heute am stärksten', 'Biggest moves today'),
    @('ausgelöst', 'triggered'),
    @('aktiv', 'active'),
    @('Keine aktiven Alarme', 'No active alerts'),
    @('Beträge zeigen', 'Show amounts'),
    @('Privat', 'Private'),
    @('Anpassen', 'Customize'),
    @('Ausblenden', 'Hide'),
    @('Einblenden', 'Show'),
    @('Zeilen bei den Bewegungen', 'Rows of moves'),
    @('Offen lassen (bis Esc)', 'Keep open (until Esc)'),
    @('Ein Klick auf das Tray-Symbol öffnet den Kurzblick', 'One click on the tray icon opens the glance'),
    @('Fenstertitel und Taskleiste zeigen das Tagesergebnis', 'Window title and taskbar show today''s result'),
    @('Daten importieren (Zip) ...', 'Import data (zip) ...'),
    @('Zweitkopie der Sicherung', 'Second copy of the backup'),
    @('Zweitkopie der Sicherung (KOPIE) ...', 'Second copy of the backup (KOPIE) ...'),
    @('Zweitkopie ...', 'Second copy ...'),
    @('Zweitkopie', 'Second copy'),
    @('Tägliche Sicherung zusätzlich in einen Ordner deiner Wahl (OneDrive, USB-Stick)', 'Daily backup also into a folder of your choice (OneDrive, USB stick)'),
    @('Zweitkopie: tägliche Sicherung zusätzlich in einen Ordner deiner Wahl', 'Second copy: daily backup also into a folder of your choice'),
    @('Einmal am Tag legt das Widget zusätzlich eine ZIP-Datei mit deinen Daten in diesen Ordner, z. B. OneDrive, ein Netzlaufwerk oder einen USB-Stick. Die letzten 10 Dateien dieses PCs bleiben.', 'Once a day the widget also puts a ZIP file with your data into this folder, e.g. OneDrive, a network drive or a USB stick. The last 10 files of this PC are kept.'),
    @('Die Datei ist nicht verschlüsselt: Wer den Ordner lesen kann, sieht Depot und Buchungen. Zugangsschlüssel und Push-Zugang werden nicht mitgesichert.', 'The file is not encrypted: anyone who can read the folder sees your depot and bookings. Access keys and push access are not included.'),
    @('Ordner:', 'Folder:'),
    @('(aus)', '(off)'),
    @('Ordner wählen ...', 'Choose folder ...'),
    @('Jetzt sichern', 'Copy now'),
    @('Ausschalten', 'Turn off'),
    @('Ordner für die Zweitkopie', 'Folder for the second copy'),
    @('Zurückholen: Datei > Daten importieren (Zip) (ersetzt alle Daten, vorher Backup).', 'To restore: File > Import data (zip) (replaces all data, backup first).'),
    @('Stand an einem Tag', 'Holdings on a day'),
    @('Dieses Jahr', 'This year'),
    @('Letztes Jahr', 'Last year'),
    @('Letzte 12 Monate', 'Last 12 months'),
    @('Letzter Monat', 'Last month'),
    @('Eigener Zeitraum', 'Custom period'),
    @('Von', 'From'),
    @('Bis', 'To'),
    @('bis', 'to'),
    @('Kurs vom', 'Price of'),
    @('Gewinn / Verlust', 'Profit / Loss'),
    @('Stück Anfang', 'Shares start'),
    @('Stück Ende', 'Shares end'),
    @('Wert Anfang', 'Value start'),
    @('Wert Ende', 'Value end'),
    @('Stand an einem Tag ...', 'Holdings on a day ...'),
    @('Ergebnis in einem Zeitraum ...', 'Result for a period ...'),
    @('Depot an einem früheren Tag: Bestand, Wert und Gewinn', 'Depot on a past day: holdings, value and profit'),
    @('Ergebnis zwischen zwei Tagen: Kursentwicklung, Käufe, Verkäufe, Dividenden', 'Result between two days: prices, buys, sales, dividends'),
    @('{0} Positionen am Abend des {1}', '{0} positions at the end of {1}'),
    @('An diesem Tag gab es laut Buchungen keine bewertbare Position.', 'According to the bookings there was no position to value on this day.'),
    @('Beträge in {0} mit Schlusskursen und Wechselkursen dieses Tages (heute: letzter geladener Kurs). Stück und Kurs in den Einheiten von damals (vor späteren Splits). Nur Bestände aus Buchungen.', 'Amounts in {0} at the closes and exchange rates of that day (today: last loaded price). Shares and price in the units of that day (before later splits). Only holdings from bookings.'),
    @('Teilweise mit heutigem Wechselkurs gerechnet.', 'Partly calculated with todays exchange rate.'),
    @('Ohne Kurs, nicht in der Summe:', 'No price, not in the total:'),
    @('Das Startdatum muss vor dem Enddatum liegen.', 'The start date must be before the end date.'),
    @('Ergebnis im Zeitraum: {0}', 'Result in the period: {0}'),
    @('In diesem Zeitraum gibt es keine bewertbare Position.', 'No position to value in this period.'),
    @('Beträge in {0}. Ergebnis = Wert Ende - Wert Anfang - Käufe + Verkäufe + Dividenden; es zählt jeweils der Stand am Tagesende. G/V % bezieht sich auf Wert Anfang plus Käufe (keine zeitgewichtete Rendite, dafür: Seite Monate).', 'Amounts in {0}. Result = value end - value start - buys + sales + dividends; each as of the end of the day. P/L % relates to value start plus buys (not a time-weighted return, see page Months).'),
    @('Buchungsprüfung', 'Booking check'),
    @('Buchungsprüfung (AUDIT) ...', 'Booking check (AUDIT) ...'),
    @('Buchungsprüfung: Fehler und Lücken in den Buchungen finden', 'Booking check: find errors and gaps in the bookings'),
    @('Stufe', 'Level'),
    @('Befund', 'Finding'),
    @('Was tun', 'What to do'),
    @('Warnung', 'Warning'),
    @('ausgeblendet', 'hidden'),
    @('Ausgeblendete zeigen', 'Show hidden'),
    @('Buchungen anzeigen', 'Show bookings'),
    @('Ist in Ordnung', 'This is fine'),
    @('Wieder einblenden', 'Show again'),
    @('Neu prüfen', 'Check again'),
    @('Fehler: {0}   Warnungen: {1}   Hinweise: {2}   (Buchungen: {3}, Positionen: {4})', 'Errors: {0}   Warnings: {1}   Notes: {2}   (bookings: {3}, positions: {4})'),
    @('Keine offenen Auffälligkeiten ({0} Buchungen, {1} Positionen).', 'Nothing open to check ({0} bookings, {1} positions).'),
    @('Ausgeblendet: {0}', 'Hidden: {0}'),
    @('Aktiensplits nicht geladen für {0}: Befunde zu Stückzahlen können dort falsch sein.', 'Stock splits not loaded for {0}: findings about share counts may be wrong there.'),
    @('{0} ohne lesbares Datum', '{0} without a readable date'),
    @('{0} mit Datum in der Zukunft', '{0} dated in the future'),
    @('Dividende ohne Betrag', 'Dividend without an amount'),
    @('Abzug ({0}) größer als die Dividende ({1})', 'Deduction ({0}) larger than the dividend ({1})'),
    @('{0} mit Stück oder Kurs 0', '{0} with 0 shares or price'),
    @('{0} doppelt gebucht? Gleicher Tag, gleiche Stückzahl und gleicher Kurs', '{0} booked twice? Same day, same shares and same price'),
    @('Käufe / Verkäufe in mehreren Währungen ({0})', 'Buys / sells in several currencies ({0})'),
    @('Verkauf von {0} Stück, laut Buchungen waren nur {1} im Bestand', 'Sale of {0} shares, but the bookings show only {1} held'),
    @('Dividende ohne Bestand laut Buchungen', 'Dividend without a holding in the bookings'),
    @('Portfolio zeigt {0} Stück, die Buchungen ergeben {1}', 'Portfolio shows {0} shares, the bookings give {1}'),
    @('Position ohne Käufe in den Buchungen', 'Position without buys in the bookings'),
    @('Position in {0}, gebucht wurde in {1}', 'Position in {0}, but booked in {1}'),
    @('Buchung in der Historie korrigieren', 'Correct the booking in the history'),
    @('Datum prüfen', 'Check the date'),
    @('Betrag eintragen oder Buchung löschen', 'Enter the amount or delete the booking'),
    @('Brutto und Steuer prüfen', 'Check gross amount and tax'),
    @('Die Buchung wird in Berechnungen übersprungen', 'Calculations skip this booking'),
    @('Wenn es kein Teilverkauf bzw. Teilkauf war: eine Buchung löschen', 'If these were not two partial fills: delete one booking'),
    @('Die Positionsberechnung nutzt nur die erste Währung', 'The position calculation only uses the first currency'),
    @('Fehlenden Kauf nachtragen (oder Menge prüfen)', 'Add the missing buy (or check the quantity)'),
    @('Fehlt ein Kauf, oder stimmt das Symbol nicht?', 'Is a buy missing, or is the symbol wrong?'),
    @('Fehlende Buchungen nachtragen oder die Position aus den Buchungen neu berechnen', 'Add missing bookings or recalculate the position from the bookings'),
    @('Ohne Kaufbuchung fehlt sie im Verlauf (Kaufdaten nachtragen)', 'Without a buy booking it is missing from the history (add buy dates)'),
    @('Währung der Position prüfen', 'Check the position currency'),
    @('Währungseffekt: welcher Teil des Ergebnisses kommt vom Kurs, welcher vom Wechselkurs', 'Currency effect: which part of the result comes from the price, which from the exchange rate'),
    @('Ergebnis je Position', 'Result per position'),
    @('Währungseffekt', 'Currency effect'),
    @('FX Kauf', 'FX bought'),
    @('FX heute', 'FX today'),
    @('Kursgewinn', 'Market profit'),
    @('Währungsgewinn', 'Currency profit'),
    @('Kurs %', 'Market %'),
    @('Währung %', 'Currency %'),
    @('Offene Positionen in {0}: Kurs {1}, Währung {2} auf den Einstand.', 'Open positions in {0}: price {1}, currency {2} on the cost.'),
    @('Keine offenen Positionen mit Buchungen, Kurs und Wechselkurs.', 'No open positions with bookings, price and exchange rate.'),
    @('Kursgewinn: Kursänderung zum durchschnittlichen Wechselkurs deiner Käufe. Währungsgewinn: Änderung des Wechselkurses auf den heutigen Wert. Zusammen ergeben sie den unrealisierten Gewinn. Stück laut Buchungen; FX = Basiswährung je 1 Einheit.', 'Market profit: price change at the average exchange rate of your buys. Currency profit: change of the exchange rate on todays value. Together they are the unrealised profit. Shares as booked; FX = base currency per 1 unit.'),
    @('Nicht enthalten:', 'Not included:'),
    @('Beträge in {0}. Einstand = gleitender Durchschnitt zum Wechselkurs am Kauftag (inkl. Kaufgebühren), Splits berücksichtigt. Gesamt % bezieht sich auf alle Käufe. XIRR ab 30 Tagen Haltedauer.', 'Amounts in {0}. Cost = moving average at the rate of the buy day (buy fees included), splits applied. Total % refers to all buys. XIRR from 30 days held.'),
    @('Tage', 'Days'),
    @('Alle Verkäufe ausgewertet: Trefferquote, Haltedauer, Kurs seit dem Verkauf', 'All sales evaluated: win rate, holding period, price since the sale'),
    @('Jahr:', 'Year:'),
    @('Alle Jahre', 'All years'),
    @('Sortieren:', 'Sort:'),
    @('Sortieren', 'Sort'),
    @('Neueste zuerst', 'Newest first'),
    @('Bestes Ergebnis zuerst', 'Best result first'),
    @('Schlechtestes zuerst', 'Worst first'),
    @('Längste Haltedauer zuerst', 'Longest held first'),
    @('Erstkauf', 'First buy'),
    @('Seit Verkauf %', 'Since sale %'),
    @('Verkaufskurs', 'Sale price'),
    @('Verkaufswert', 'Sale value'),
    @('G/V', 'Profit'),
    @('G/V %', 'Profit %'),
        @('Jede Zeile ist ein Verkauf. G/V wie im Jahresreport (Durchschnittskosten, Kurs am Buchungstag, inkl. Gebühren); die Haltedauer zählt die ältesten Stücke zuerst. Tage: wie lange die verkauften Stücke gehalten wurden. Seit Verkauf: heutiger Kurs gegen deinen Verkaufskurs.', 'Each row is one sale. Profit as in the yearly report (average cost, rate on the booking day, fees included); the holding period takes the oldest shares first. Days: how long the sold shares were held. Since sale: today''s price against your sale price.'),
    @('Noch keine Verkäufe gebucht. Hier erscheint jeder Verkauf mit Ergebnis und Haltedauer.', 'No sales booked yet. Every sale appears here with its result and holding period.'),
    @('Verkäufe: {0}   |   Trefferquote {1:N0} % ({2} mit Gewinn, {3} mit Verlust)   |   Summe {4}', 'Sales: {0}   |   Win rate {1:N0} % ({2} with a gain, {3} with a loss)   |   Total {4}'),
    @('Ø Gewinn {0}   |   Ø Verlust {1}   |   Profitfaktor {2}   |   Ø Haltedauer: Gewinner {3} Tage, Verlierer {4} Tage', 'Avg gain {0}   |   Avg loss {1}   |   Profit factor {2}   |   Avg days held: winners {3}, losers {4}'),
    @('Bester: {0}   |   Schwächster: {1}', 'Best: {0}   |   Worst: {1}'),
    @('Abgeschlossene Trades', 'Closed trades'),
    @('IBKR-Import (nur lesen)', 'IBKR import (read-only)'),
    @('IBKR-Import (nur lesen) ...', 'IBKR import (read-only) ...'),
    @('IBKR einrichten', 'Set up IBKR'),
    @('neu', 'new'),
    @('schon importiert', 'already imported'),
    @('schon vorhanden (von Hand oder CSV)', 'already there (manual or CSV)'),
    @('Symbol eintragen', 'enter symbol'),
    @('nur mit Cash-Konto', 'needs cash account'),
    @('Bericht {0}: {1} neu, {2} schon importiert, {3} ohne Symbol. Offene Positionen: {4}.', 'Report {0}: {1} new, {2} already imported, {3} without symbol. Open positions: {4}.'),
    @('Nicht unterstützt und ausgelassen: {0}', 'Not supported and left out: {0}'),
    @('Abruf abgebrochen.', 'Fetch cancelled.'),
    @('Abrufen', 'Fetch'),
    @('Bitte den Flex-Token eintragen (nur Ziffern und Buchstaben). Siehe Anleitung.', 'Please enter the Flex token (letters and digits only). See the guide.'),
    @('Bitte die Query-ID eintragen (eine Zahl). Siehe Anleitung.', 'Please enter the query ID (a number). See the guide.'),
    @('Bericht wird bei IBKR angefordert ...', 'Requesting the report from IBKR ...'),
    @('keine Verbindung zu IBKR (Zeitüberschreitung oder kein Netz)', 'no connection to IBKR (timeout or offline)'),
    @('IBKR erstellt den Bericht ...', 'IBKR is preparing the report ...'),
    @('Noch nicht fertig, neuer Versuch in {0} s ... {1}', 'Not ready yet, retrying in {0} s ... {1}'),
    @('Abruf fehlgeschlagen:', 'Fetch failed:'),
    @('stimmt', 'matches'),
    @('Buchungen unvollständig - Position wie bei IBKR gesetzt', 'bookings incomplete - position set as at IBKR'),
    @('weicht ab', 'differs'),
    @('Nichts ausgewählt.', 'Nothing selected.'),
    @('Das IBKR-Depot konnte nicht geöffnet werden.', 'The IBKR portfolio could not be opened.'),
    @('Position nicht übernommen -', 'Position not taken over -'),
    @('Positionen nicht übernommen: der Bericht ist älter als die neueste Buchung.', 'Positions not taken over: the report is older than the newest booking.'),
    @('Importiert ins Depot ''{0}'': {1} Buchungen, {2} Cash-Bewegungen.', 'Imported into portfolio ''{0}'': {1} bookings, {2} cash entries.'),
    @('Abgleich der Buchungen mit IBKR: {0} von {1} Werten stimmen.', 'Bookings compared with IBKR: {0} of {1} instruments match.'),
    @('Abweichungen kommen meist von Käufen vor dem Berichtszeitraum, Überträgen oder Kapitalmaßnahmen.', 'Differences usually come from buys before the report period, transfers or corporate actions.'),
    @('Flex-Token', 'Flex token'),
    @('Query-ID', 'Query ID'),
    @('XML-Datei laden ...', 'Load XML file ...'),
    @('Anleitung', 'Guide'),
    @('Token löschen', 'Delete token'),
    @('Token verschlüsselt speichern (nur dieses Windows-Konto)', 'Store the token encrypted (this Windows account only)'),
    @('Nur lesen: das Widget holt einen Bericht und kann bei IBKR nichts ändern oder handeln. Gebucht wird in ein eigenes IBKR-Depot, erst nach ''Importieren''.', 'Read-only: the widget fetches a report and cannot change or trade anything at IBKR. Bookings go into a separate IBKR portfolio, only after ''Import''.'),
    @('IBKR-Symbol', 'IBKR symbol'),
    @('Kosten', 'Costs'),
    @('Stück laut IBKR', 'Shares at IBKR'),
    @('Stück aus Buchungen', 'Shares from bookings'),
    @('Stück Differenz', 'Share difference'),
    @('Positionen wie bei IBKR setzen (Stück und Einstand aus dem Bericht)', 'Set positions as at IBKR (shares and cost basis from the report)'),
    @('Cash mitführen: Ein-/Auszahlungen, Zinsen, Gebühren (Saldo stimmt nur mit voller Kontohistorie)', 'Track cash: deposits, withdrawals, interest, fees (balance needs the full account history)'),
    @('Gespeicherter Token gelöscht. Im Client Portal kannst du ihn zusätzlich ungültig machen.', 'Stored token deleted. You can also revoke it in the Client Portal.'),
    @('Datei konnte nicht gelesen werden:', 'The file could not be read:'),
    @('Import fehlgeschlagen:', 'Import failed:'),
    @('IBKR: {0} Einträge importiert', 'IBKR: {0} entries imported'),
    @('So richtest du den Zugang im IBKR Client Portal ein (Menünamen können leicht abweichen):', 'How to set up access in the IBKR Client Portal (menu names may differ slightly):'),
    @('1. Performance & Reports > Flex Queries öffnen.', '1. Open Performance & Reports > Flex Queries.'),
    @('2. Bei ''Activity Flex Query'' auf + klicken und einen Namen vergeben, z. B. TerminalWidget.', '2. Next to ''Activity Flex Query'' click + and give it a name, e.g. TerminalWidget.'),
    @('3. Diese Abschnitte hinzufügen, jeweils alle Felder auswählen:', '3. Add these sections and select all fields in each:'),
    @('     - Account Information', '     - Account Information'),
    @('     - Trades (Executions)', '     - Trades (Executions)'),
    @('     - Cash Transactions (Dividenden, Payment in Lieu, Quellensteuer, Ein-/Auszahlungen, Zinsen, Gebühren; Detail)', '     - Cash Transactions (dividends, payment in lieu, withholding tax, deposits/withdrawals, interest, fees; detail)'),
    @('     - Open Positions (Summary)', '     - Open Positions (Summary)'),
    @('4. Format: XML. Zeitraum: Last 365 Calendar Days. Datumsformat: yyyyMMdd.', '4. Format: XML. Period: Last 365 Calendar Days. Date format: yyyyMMdd.'),
    @('5. Speichern und die Query-ID (eine Zahl) notieren.', '5. Save and note the query ID (a number).'),
    @('6. Auf derselben Seite den Flex Web Service einschalten und einen Token erzeugen. Eine längere Gültigkeit wählen (höchstens 1 Jahr), sonst läuft er schnell ab.', '6. On the same page enable the Flex Web Service and create a token. Choose a longer lifetime (1 year at most), otherwise it expires quickly.'),
    @('7. Query-ID und Token hier eintragen und ''Abrufen'' klicken.', '7. Enter query ID and token here and click ''Fetch''.'),
    @('Der Token kann nur Berichte abrufen, nicht handeln. Trotzdem wie ein Passwort behandeln: niemandem schicken. Das Widget speichert ihn verschlüsselt (nur dein Windows-Konto) und sendet ihn nur an interactivebrokers.com.', 'The token can only fetch reports, it cannot trade. Still treat it like a password: send it to nobody. The widget stores it encrypted (your Windows account only) and sends it only to interactivebrokers.com.'),
    @('Älter als 365 Tage: die Query im Client Portal mit eigenem Zeitraum ausführen (je höchstens ein Jahr), als XML speichern und hier mit ''XML-Datei laden'' importieren. Doppelte Zeilen werden erkannt.', 'Older than 365 days: run the query in the Client Portal with a custom period (one year at most each), save it as XML and import it here with ''Load XML file''. Duplicate rows are recognised.'),
    @('Der Bericht ist nicht live: heutige Trades erscheinen meist erst am nächsten Tag.', 'The report is not live: today''s trades usually appear the next day.'),
    @('Gesamtbericht aller Seiten (HTML) ...', 'Full report of all pages (HTML) ...'),
    @('Depotbericht', 'Portfolio report'),
    @('Ohne vollständige Buchungen und daher nicht im Verlauf:', 'Without complete bookings and therefore not in the history:'),
    @('Ohne Kursverlauf:', 'Without price history:'),
    @('Werte in {0}', 'Values in {0}'),
    @('Rendite je Position', 'Return per position'),
    @('Aufteilung nach Position', 'Allocation by position'),
    @('Aufteilung nach Währung', 'Allocation by currency'),
    @('Aufteilung nach Sektor', 'Allocation by sector'),
    @('Aufteilung nach Land', 'Allocation by country'),
    @('Unbekannt', 'Unknown'),
    @('Rendite je Monat (zeitgewichtet)', 'Return per month (time-weighted)'),
    @('Beitrag je Position', 'Contribution per position'),
    @('Erhaltene Dividenden', 'Dividends received'),
    @('Erwartete Dividenden', 'Expected dividends'),
    @('Die Analyse lädt noch - bitte kurz warten.', 'The analysis is still loading - please wait a moment.'),
    @('HTML-Bericht (*.html)', 'HTML report (*.html)'),
    @('Vor der Benchmark: {0} von {1} Monaten   |   Schnitt {2:+0.0;-0.0} Punkte   |   Bester {3}   |   Schwächster {4}', 'Ahead of the benchmark: {0} of {1} months   |   Average {2:+0.0;-0.0} points   |   Best {3}   |   Weakest {4}'),
    @('{0:00}.{1} {2:+0.0;-0.0} Punkte', '{0:00}.{1} {2:+0.0;-0.0} points'),
    @('Monate', 'Months'),
    @('Rendite je Monat und Jahr, zeitgewichtet: Ein- und Auszahlungen sind herausgerechnet', 'Return per month and year, time-weighted: deposits and withdrawals are taken out'),
    @('Anzeigen:', 'Show:'),
    @('Anzeigen', 'Show'),
    @('Abstand zur Benchmark', 'Gap to benchmark'),
    @('Zeitgewichtete Rendite aus der Wertentwicklung (Seite 1): Käufe und Verkäufe sind herausgerechnet, Dividenden zählen mit. Der erste und der laufende Monat sind nur teilweise enthalten. Gesamt = die vorhandenen Monate des Jahres verkettet.', 'Time-weighted return from the performance history (page 1): buys and sales are taken out, dividends count. The first and the current month are only partly covered. Total = the available months of the year chained.'),
    @('Keine Benchmark-Daten - oben ein Symbol eintragen.', 'No benchmark data - enter a symbol above.'),
    @('Positive Monate: {0} von {1}   |   Schnitt {2:+0.0;-0.0}%   |   Bester {3}   |   Schwächster {4}', 'Positive months: {0} of {1}   |   Average {2:+0.0;-0.0}%   |   Best {3}   |   Weakest {4}'),
    @('R 1T', 'R 1d'),
    @('unbegrenzt', 'no end'),
    @('1 Woche', '1 week'),
    @('1 Monat', '1 month'),
    @('3 Monate', '3 months'),
    @('vs. Vortag', 'vs. prev. close'),
    @('Ausschnitt', 'View'),
    @(', inkl. Pre', ', incl. pre'),
    @(', inkl. Post', ', incl. post'),
    @('EK', 'Avg'),
    @('Trailing-Stopp', 'Trailing stop'),
    @('Esc / F11 / Doppelklick = schließen  |  1-6 / Rad = Zeitraum  |  Strg+Rad = Zoom  |  Ziehen = Messen  |  Pfeile = Ticker', 'Esc / F11 / double-click = close  |  1-6 / wheel = period  |  Ctrl+wheel = zoom  |  drag = measure  |  arrows = ticker'),
    @('Sparrechner', 'Savings calculator'),
    @('Sparrechner ...', 'Savings calculator ...'),
    @('Bitte nur Zahlen eingeben.', 'Please enter numbers only.'),
    @('Nach {0} Jahren bei {1:0.##} % p.a.: {2}, davon eingezahlt {3}.', 'After {0} years at {1:0.##} % p.a.: {2}, of which paid in {3}.'),
    @('Spanne von {0:0.##} % bis {1:0.##} %: {2} bis {3}. In heutiger Kaufkraft (Mitte): {4}.', 'Range from {0:0.##} % to {1:0.##} %: {2} to {3}. In todays purchasing power (middle): {4}.'),
    @('In heutiger Kaufkraft: {0}.', 'In todays purchasing power: {0}.'),
    @('ist schon erreicht.', 'is already reached.'),
    @('wird so innerhalb von 60 Jahren nicht erreicht.', 'is not reached within 60 years this way.'),
    @('wäre etwa {0} erreicht (in {1:0.#} Jahren).', 'would be reached around {0} (in {1:0.#} years).'),
    @('Ziel {0}', 'Goal {0}'),
    @('Für das Ziel am Ende der Laufzeit ist keine Sparrate nötig.', 'No monthly saving is needed to reach the goal by the end.'),
    @('Für das Ziel nach {0} Jahren wäre eine Sparrate von {1} je Monat nötig.', 'Reaching the goal after {0} years would need {1} per month.'),
    @('oben', 'high'),
    @('Mitte', 'middle'),
    @('unten', 'low'),
    @('Eingezahlt', 'Paid in'),
    @('Ziel', 'Goal'),
    @('Exportiert:', 'Exported:'),
    @('Startwert ({0})', 'Start value ({0})'),
    @('Sparrate je Monat ({0})', 'Monthly saving ({0})'),
    @('Ziel ({0}, optional)', 'Goal ({0}, optional)'),
    @('Rendite p.a. %', 'Return p.a. %'),
    @('Spanne +/- %', 'Range +/- %'),
    @('Laufzeit (Jahre)', 'Duration (years)'),
    @('Sparrate steigt p.a. %', 'Saving rises p.a. %'),
    @('Inflation p.a. %', 'Inflation p.a. %'),
    @('Deine Annahmen', 'Your assumptions'),
    @('Jahre', 'Years'),
    @('Kaufkraft (Mitte)', 'Purchasing power (middle)'),
    @('Rechenbeispiel mit deinen Annahmen und gleichbleibender Rendite. Keine Vorhersage und keine Anlageberatung. Ohne Steuern und Gebühren; echte Kurse schwanken.', 'A calculation with your assumptions and a steady return. Not a forecast and not investment advice. Without taxes and fees; real prices fluctuate.'),
    @('Als CSV speichern ...', 'Save as CSV ...'),
    @('Startwert unvollständig: für {0} Positionen fehlt noch ein Kurs.', 'Start value incomplete: {0} positions have no price yet.'),
    @('Position im Detail (POS)', 'Position details (POS)'),
    @('Je Jahr', 'Per year'),
    @('Je Broker', 'Per broker'),
    @('Buchungen', 'Bookings'),
    @('Gekauft', 'Bought'),
    @('Verkauft', 'Sold'),
    @('Orders', 'Orders'),
    @('Buchung erfassen ...', 'Add booking ...'),
    @('erster Kauf', 'first buy'),
    @('Beträge in', 'amounts in'),
    @('ohne Angabe', 'not given'),
    @('Gesamtergebnis', 'Total result'),
    @('Dividende auf Einstand', 'Dividend on cost'),
    @('Anteil im Depot', 'Share of portfolio'),
    @('Keine Buchungen: Werte aus dem Portfolio-Editor, Einstand zum heutigen Wechselkurs.', 'No bookings: figures from the portfolio editor, cost at todays exchange rate.'),
    @('Das Portfolio zeigt eine andere Stückzahl als die Buchungen. Ergebnis und Einstand beruhen auf den Buchungen.', 'The portfolio shows a different share count than the bookings. Result and cost are based on the bookings.'),
    @('Quellen:', 'Sources:'),
    @('Quellen', 'Sources'),
    @('Gemerkt', 'Saved'),
    @('Positionen', 'Positions'),
    @('1J', '1Y'),
    @('3J', '3Y'),
    @('Dividenden im Jahr', 'Dividends this year'),
    @('Buchgewinn', 'Unrealised gain'),
    @('Größter Rückgang', 'Max drawdown'),
    @('Schwankung p.a.', 'Volatility p.a.'),
    @('Beste Position', 'Best position'),
    @('Schwächste Position', 'Weakest position'),
    @('Gegen Benchmark', 'Versus benchmark'),
    @('Gebühren', 'Fees'),
    @('Alarm-Übersicht ...', 'Alert overview ...'),
    @('Alarm-Übersicht', 'Alert overview'),
    @('erfüllt', 'met'),
    @('Punkte', 'points'),
    @('Alarm bearbeiten', 'Edit alert'),
    @('Wiederholen', 'Repeat'),
    @('Unverändert (bis {0})', 'Unchanged (until {0})'),
    @('Unverändert (ohne Ende)', 'Unchanged (no end)'),
    @('Gültig', 'Valid'),
    @('Auch aufs Handy schicken', 'Also send to the phone'),
    @('Aktiv', 'Active'),
    @('Ausgelöst', 'Triggered'),
    @('Pausiert', 'Paused'),
    @('Abgelaufen', 'Expired'),
    @('einmalig', 'once'),
    @('{0} von {1} Alarmen. Aktive nach Abstand sortiert, der nächste oben.', '{0} of {1} alerts. Active ones sorted by distance, closest first.'),
    @('Filter', 'Filter'),
    @('Abstand', 'To go'),
    @('So weit muss sich der Wert noch bewegen, bis der Alarm auslöst', 'How far the value still has to move before the alert fires'),
    @('Gültig bis', 'Valid until'),
    @('Bearbeiten ...', 'Edit ...'),
    @('Wieder scharf', 'Arm again'),
    @('Bis morgen pausieren', 'Pause until tomorrow'),
    @('Rückgängig', 'Undo'),
    @('Verlauf ...', 'History ...'),
    @('Alarm {0} {1} gelöscht', 'Alert {0} {1} deleted'),
    @('CSV export ...', 'CSV export ...'),
    @('{0} Einträge (höchstens 500)', '{0} entries (500 at most)'),
    @('Ziele je Depot in {0} - in die Ziel-Spalten tippen (leer = kein Ziel)', 'Goals per portfolio in {0} - type into the goal columns (empty = no goal)'),
    @('Ziel Wert', 'Value goal'),
    @('Stand', 'Progress'),
    @('Div. 12 Monate', 'Div. 12 months'),
    @('Ziel Dividenden', 'Dividend goal'),
    @('Stand ', 'Progress '),
    @('In diesem Depot dieses Jahr gebucht: {0}', 'Booked in this portfolio this year: {0}'),
    @('{0} Position(en) ohne Kurs', '{0} position(s) without a quote'),
    @('* mit zwischengespeicherten Kursen', '* with cached quotes'),
    @('+ Dividendendaten fehlen noch für {0} Position(en)', '+ dividend data still missing for {0} position(s)'),
    @('Ziele gespeichert', 'Goals saved'),
    @('Suche', 'Search'),
    @('Broker zuweisen ...', 'Assign broker ...'),
    @('Broker zuweisen', 'Assign broker'),
    @('Broker für {0} markierte Buchung(en), leer = entfernen', 'Broker for {0} selected booking(s), empty = remove'),
    @('Alle Broker', 'All brokers'),
    @('(ohne Broker)', '(no broker)'),
    @('{4} Buchungen  |  realisiert {0}: {1:+0.00;-0.00} {2}  |  gesamt: {3:+0.00;-0.00} {2}  (aktueller Kurs)', '{4} bookings  |  realised {0}: {1:+0.00;-0.00} {2}  |  total: {3:+0.00;-0.00} {2}  (current rate)'),
    @('Zum Löschen bitte genau eine Buchung markieren.', 'To delete, select exactly one booking.'),
    @('Volumen', 'Volume'),
    @('je Order', 'per order'),
    @('vom Volumen', 'of volume'),
    @('Kosten und Zinsen je Jahr', 'Costs and interest per year'),
    @('je Depot', 'by portfolio'),
    @('je Broker', 'by broker'),
    @('Gruppierung', 'Grouping'),
    @('Beträge in {0}. Nur Käufe und Verkäufe, alle Depots. Broker vergibst du in der Transaktionshistorie.', 'Amounts in {0}. Buys and sells only, all portfolios. Assign brokers in the transaction history.'),
    @('Nächste Termine', 'Upcoming dates'),
    @('Keine Termine in 45 Tagen bekannt', 'No dates known for the next 45 days'),
    @('Ziel {0:N0}%', 'Goal {0:N0}%'),
    @('morgen', 'tomorrow'),
    @('in {0} T', 'in {0} d'),
    @('Übersicht beim Start öffnen', 'Open overview at start'),
    @('Übersicht (F6)', 'Overview (F6)'),
    @('Übersicht', 'Overview'),
    @('Noch keine Positionen', 'No positions yet'),
    @('Im Tab Portfolio eine Position anlegen oder eine CSV-Datei importieren.', 'Add a position in the Portfolio tab or import a CSV file.'),
    @('heute', 'today'),
    @('Gesamt', 'Total'),
    @('{0} ohne Kurs: zum Einstand gerechnet', '{0} without a price: counted at cost'),
    @('Gespeicherte Kurse, Aktualisierung läuft', 'Saved prices, refreshing'),
    @('5 Tage (heutige Stückzahlen)', '5 days (current share counts)'),
    @('Verlauf erscheint, sobald alle Kurse geladen sind', 'The trend appears once all prices are loaded'),
    @('Depot heute', 'Portfolio today'),
    @('nach Wert', 'by value'),
    @('+ {0} weitere im Portfolio-Tab', '+ {0} more in the Portfolio tab'),
    @('Keine Positionen', 'No positions'),
    @('Übrige', 'Other'),
    @('Watchlist in Bewegung', 'Watchlist movers'),
    @('ohne Depotwerte', 'excluding holdings'),
    @('Noch keine Kurse', 'No prices yet'),
    @('Neueste Meldungen', 'Latest news'),
    @('Noch keine Meldungen geladen (Tab News)', 'No news loaded yet (News tab)'),
    @('Importieren ...', 'Import ...'),
    @('Dieses Theme löschen', 'Delete this theme'),
    @('Bitte einen eigenen Namen eingeben (höchstens 30 Zeichen, nicht der Name eines eingebauten Themes).', 'Please enter your own name (30 characters at most, not the name of a built-in theme).'),
    @('Bitte erst einen eigenen Namen eingeben.', 'Please enter your own name first.'),
    @('Theme exportiert', 'Theme exported'),
    @('Die Datei ist kein gültiges Theme.', 'The file is not a valid theme.'),
    @('Theme löschen:', 'Delete theme:'),
    @('Tastenkürzel und Favoriten', 'Shortcuts and favourites'),
    @('Taste z. B. ''Strg+Shift+S'' oder ''J''. Eigene Kürzel haben Vorrang vor den eingebauten. Favoriten stehen im Menü ''Favoriten'' und im Rechtsklick auf einen Ticker.', 'Key e.g. ''Strg+Shift+S'' (Strg = Ctrl) or ''J''. Your shortcuts win over built-in ones. Favourites appear in the ''Favourites'' menu and on right-clicking a ticker.'),
    @('Aktion', 'Action'),
    @('Eigene Taste', 'Your key'),
    @('Favorit', 'Favourite'),
    @('Favoriten', 'Favourites'),
    @('Nach oben', 'Move up'),
    @('Nach unten', 'Move down'),
    @('Diese Taste geht nicht:', 'This key cannot be used:'),
    @('Tastenkürzel', 'Shortcuts'),
    @('Doppelt vergeben:', 'Used twice:'),
    @('Jetzt aktualisieren', 'Refresh now'),
    @('Zusammenfassung', 'Summary'),
    @('Gewinner / Verlierer', 'Movers'),
    @('Ziele und Kosten', 'Goals and costs'),
    @('Nachkauf-Rechner', 'Add-on buy calculator'),
    @('Transaktion buchen', 'Book a transaction'),
    @('Transaktionshistorie', 'Transaction history'),
    @('Kombinierter Alarm', 'Combined alert'),
    @('Alarm-Vorlagen', 'Alert templates'),
    @('Alarm-Verlauf', 'Alert history'),
    @('Privat-Modus', 'Privacy mode'),
    @('Nächstes Theme', 'Next theme'),
    @('Zielkurs für den aktiven Ticker', 'Target price for the active ticker'),
    @('Preisachse automatisch', 'Price axis automatic'),
    @('Broker-CSV importieren', 'Import broker CSV'),
    @('Kennzahlen-Kacheln', 'Key figure tiles'),
    @('Haken = anzeigen. Reihenfolge mit den Pfeilen.', 'Tick = show. Order with the arrows.'),
    @('Ergebnis', 'Result'),
    @('Rendite p.a.', 'Return p.a.'),
    @('Dividenden', 'Dividends'),
    @('Im Zeitraum', 'In period'),
    @('Profil:', 'Profile:'),
    @('Aktuelle Spalten speichern ...', 'Save current columns ...'),
    @('Spaltenset speichern', 'Save column set'),
    @('Name (vorhandener Name wird ersetzt):', 'Name (an existing name is replaced):'),
    @('Für dieses Layout merken', 'Use for this layout'),
    @('Spaltenset mit dem Layout verknüpft', 'Column set linked to the layout'),
    @('Für diese Watchlist-Gruppe merken', 'Use for this watchlist group'),
    @('Spaltenset mit der Gruppe verknüpft', 'Column set linked to the group'),
    @('Dieses Spaltenset löschen', 'Delete this column set'),
    @('Spaltenset löschen:', 'Delete column set:'),
    @('Alle Verknüpfungen entfernen', 'Remove all links'),
    @('Eigenes Theme ...', 'Own theme ...'),
    @('Aktuelle Ansicht als Profil speichern ...', 'Save current view as profile ...'),
    @('Profil speichern', 'Save profile'),
    @('Name, z. B. Arbeit oder Privat:', 'Name, e.g. Work or Home:'),
    @('Aktives Profil löschen', 'Delete active profile'),
    @('Profil löschen:', 'Delete profile:'),
    @('Spaltensets', 'Column sets'),
    @('Profile', 'Profiles'),
    @('Farbregeln ...', 'Colour rules ...'),
    @('Kennzahlen-Kacheln ...', 'Key figure tiles ...'),
    @('Tastenkürzel und Favoriten ...', 'Shortcuts and favourites ...'),
    @('Zielkurs ...', 'Target price ...'),
    @('Der Alarm löst erst aus, wenn beide Bedingungen gleichzeitig erfüllt sind.', 'The alert fires only when both conditions are true at the same time.'),
    @('Bedingung 1', 'Condition 1'),
    @('UND Bedingung 2', 'AND condition 2'),
    @('Anlegen', 'Create'),
    @('Trendlinien-Alarme lassen sich nicht kombinieren.', 'Trend line alerts cannot be combined.'),
    @('Trailing % geht nur als erste Bedingung.', 'Trailing % only works as the first condition.'),
    @('Depot-Bedingungen lassen sich nur mit Depot-Bedingungen kombinieren.', 'Portfolio conditions can only be combined with portfolio conditions.'),
    @('Zwei gleiche Bedingungen ergeben keinen Sinn.', 'Two identical conditions make no sense.'),
    @('Depot-Positionen', 'Portfolio positions'),
    @('Ganze Watchlist', 'Whole watchlist'),
    @('Gruppe', 'Group'),
    @('UND', 'AND'),
    @('Eine Vorlage legt denselben Alarm für viele Ticker an. Nur Bedingungen ohne festen Kurs.', 'A template creates the same alert for many tickers. Only conditions without a fixed price.'),
    @('Anwenden auf', 'Apply to'),
    @('Anwenden ...', 'Apply ...'),
    @('Neue Vorlage', 'New template'),
    @('UND (optional)', 'AND (optional)'),
    @('Vorlage speichern', 'Save template'),
    @('Bitte einen Namen eingeben (höchstens 40 Zeichen).', 'Please enter a name (40 characters at most).'),
    @('Erst eine Vorlage wählen oder speichern.', 'Choose or save a template first.'),
    @('Nichts anzulegen: Die Alarme gibt es schon, oder es fehlen Positionen.', 'Nothing to create: the alerts exist already, or positions are missing.'),
    @('{0} Alarme anlegen? Bereits erfüllte lösen sofort aus.', 'Create {0} alerts? Those already met fire immediately.'),
    @('{0} Alarme angelegt.', '{0} alerts created.'),
    @('Vorwarnzeit für Termine', 'Notice lead time'),
    @('Hinweise für Positionen im Depot.', 'Notices for positions in your portfolio.'),
    @('Aus', 'Off'),
    @('Am selben Tag', 'Same day'),
    @('1 Tag vorher', '1 day before'),
    @('2 Tage vorher', '2 days before'),
    @('3 Tage vorher', '3 days before'),
    @('7 Tage vorher', '7 days before'),
    @('14 Tage vorher', '14 days before'),
    @('Ex-Dividende', 'Ex-dividend'),
    @('Quartalszahlen', 'Earnings'),
    @('Ex-Tag', 'Ex-date'),
    @('Zahltag', 'Pay date'),
    @('Keine Termine zum Exportieren', 'No dates to export'),
    @('{0} Termine exportiert', '{0} dates exported'),
    @('Export fehlgeschlagen:', 'Export failed:'),
    @('Kalender', 'Calendar'),
    @('Als .ics speichern ...', 'Save as .ics ...'),
    @('7 Tage', '7 days'),
    @('Heute', 'Today'),
    @('keine Positionen', 'no positions'),
    @('Wert jetzt', 'Value now'),
    @('{0} von {1} Positionen fehlen (keine Kurse für den Zeitraum)', '{0} of {1} positions missing (no prices for the period)'),
    @('noch keine Kurse für den Zeitraum', 'no prices for the period yet'),
    @('Stärkste', 'Strongest'),
    @('Schwächste', 'Weakest'),
    @('Bewegungen', 'Moves'),
    @('für {0} Ticker fehlen Kurse', 'prices missing for {0} tickers'),
    @('Termine', 'Dates'),
    @('nächste 7 Tage', 'next 7 days'),
    @('keine bekannt', 'none known'),
    @('Alarme', 'Alerts'),
    @('Schlagzeilen', 'Headlines'),
    @('keine geladen', 'none loaded'),
    @('Von selbst zeigen:', 'Show by itself:'),
    @('nie', 'never'),
    @('täglich', 'daily'),
    @('wöchentlich', 'weekly'),
    @('Was', 'What'),
    @('Wert', 'Value'),
    @('Zusammenfassung ...', 'Summary ...'),
    @('Kombinierter Alarm ...', 'Combined alert ...'),
    @('Alarm-Vorlagen ...', 'Alert templates ...'),
    @('Vorwarnzeit für Termine ...', 'Notice lead time ...'),
    @('Termine als .ics speichern ...', 'Save dates as .ics ...'),
    @('1 Woche pausieren', 'Pause for 1 week'),
    @('Alle Depots', 'All depots'),
    @('kein Ziel gesetzt', 'no goal set'),
    @('Ziel erreicht', 'goal reached'),
    @('es fehlen', 'missing'),
    @('Depotwert', 'Portfolio value'),
    @('noch keine Kurse für alle Positionen', 'no prices for all positions yet'),
    @('Dividenden, Prognose 12 Monate', 'Dividends, 12-month forecast'),
    @('Dieses Jahr gebucht: {0}', 'Booked this year: {0}'),
    @('Prognose unvollständig: {0} von {1} Positionen ohne Dividendendaten', 'Forecast incomplete: {0} of {1} positions without dividend data'),
    @('Beträge in {0}. Gebühren aus Buchungen und Cash-Konto, Zinsen aus dem Cash-Konto.', 'Amounts in {0}. Fees from bookings and cash account, interest from the cash account.'),
    @('Teilweise mit heutigem Wechselkurs gerechnet (Tageskurse lädt die Analyse).', 'Partly converted at today''s rate (the analysis loads daily rates).'),
    @('Ziele für das Depot ''{0}'', in {1} (leer = kein Ziel)', 'Goals for portfolio ''{0}'', in {1} (empty = no goal)'),
    @('Dividenden pro Jahr', 'Dividends per year'),
    @('Ziele speichern', 'Save goals'),
    @('Neu berechnen', 'Recalculate'),
    @('Kosten und Zinsen je Jahr und Depot', 'Costs and interest by year and portfolio'),
    @('Jahr', 'Year'),
    @('Ordergebühren', 'Order fees'),
    @('Kontogebühren', 'Account fees'),
    @('Kosten gesamt', 'Total costs'),
    @('Zinsen', 'Interest'),
    @('Bitte eine Zahl eingeben.', 'Please enter a number.'),
    @('{0} Ticker exportiert', '{0} tickers exported'),
    @('Die Datei ist zu groß.', 'The file is too large.'),
    @('Datei nicht lesbar:', 'File cannot be read:'),
    @('Keine Ticker gefunden. Erwartet wird eine Kopfzeile mit der Spalte ''Ticker''.', 'No tickers found. A header line with a ''Ticker'' column is expected.'),
    @('{0} Zeilen: {1} neue Ticker, {2} übersprungen.', '{0} rows: {1} new tickers, {2} skipped.'),
    @('Zielkurse und Notizen aus der Datei ersetzen vorhandene. Es wird nichts gelöscht. Importieren?', 'Targets and notes in the file replace existing ones. Nothing is deleted. Import?'),
    @('{0} neue Ticker importiert', '{0} new tickers imported'),
    @('Ziele und Kosten ...', 'Goals and costs ...'),
    @('Watchlist exportieren (CSV) ...', 'Export watchlist (CSV) ...'),
    @('Watchlist importieren (CSV) ...', 'Import watchlist (CSV) ...'),
    @('Value-at-Risk 95% (1 Tag, historisch)', 'Value-at-Risk 95% (1 day, historical)'),
    @('Value-at-Risk 95% (1 Zeitschritt, historisch)', 'Value-at-Risk 95% (1 step, historical)'),
    @('In 95 von 100 Zeitschritten war der Verlust kleiner als dieser Wert (aus dem gewählten Zeitraum, keine Garantie).', 'In 95 of 100 steps the loss was smaller than this (from the selected period, no guarantee).')
)) { if (-not $script:EnText.ContainsKey($pair[0])) { $script:EnText[$pair[0]] = $pair[1] } }

function Save-Config { Save-JsonState -Path $script:ConfigPath -Data $script:Config }
function Copy-ConfigValue { param($V) if ($null -eq $V) { return $null } return (ConvertTo-Json -InputObject $V -Depth 8 | ConvertFrom-Json) }

# ==============================================================================
# price axis: wheel = stretch / squeeze, drag = move, double click = automatic
# ==============================================================================
function Test-PriceAxisHit {
    param($L, [int]$X, [int]$Y)
    if ($null -eq $L -or $null -eq $L.PriceRect) { return $false }
    $my = $Y - [int]$L.OffsetY
    return ($X -gt ([int]$L.PriceRect.Right + 2) -and $my -ge [int]$L.PriceRect.Top -and $my -le [int]$L.PriceRect.Bottom)
}

function Reset-PriceScale {
    $script:PriceScale = 1.0
    $script:PriceShift = 0.0
    $script:PriceDrag = $null
    Refresh-ChartView
}

function Set-PriceScale {
    param([double]$Scale = $script:PriceScale, [double]$Shift = $script:PriceShift)
    $script:PriceScale = [math]::Min(8.0, [math]::Max(0.1, $Scale))
    $script:PriceShift = [math]::Min(4.0, [math]::Max(-4.0, $Shift))
    $script:PriceScaleKey = [string]$script:ActiveSeriesKey
    Refresh-ChartView
}

function Test-PriceScaled { return ([math]::Abs($script:PriceScale - 1.0) -gt 1e-6 -or [math]::Abs($script:PriceShift) -gt 1e-6) }

# ==============================================================================
# colour rules
# ==============================================================================
function Get-ColorRules {
    $r = @(@($script:Config.ColorRules) | Where-Object { $null -ne $_ })
    if ($r.Count -eq 0) { return @(Get-DefaultColorRules) }
    return $r
}

function Get-RuleFacts {
    # the numbers one list row is judged by (prices in the quote's currency)
    param([string]$Sym)
    $f = @{}
    $q = $script:QuoteStore[$Sym]
    if ($null -eq $q -or [double]$q.Price -le 0) { return $f }
    $px = [double]$q.Price
    $f.DayPct = [double]$q.ChangePct
    $f.DayAbsPct = [math]::Abs([double]$q.ChangePct)
    $f.Rsi = [double]$q.Rsi14
    if ([double]$q.High52 -gt 0) { $f.High52Pct = [math]::Abs($px / [double]$q.High52 - 1.0) * 100.0 }
    $levels = @()
    foreach ($a in $script:Alerts) {
        if ([string]$a.Ticker -ne $Sym -or [bool]$a.Triggered -or (Get-AlertKind ([string]$a.Condition)) -ne "PRICE") { continue }
        if ([string]$a.Currency -notmatch '^[A-Z]{3}$') { continue }
        $levels += [double](Convert-CurrencyValue -Amount ([double]$a.TargetPrice) -FromCurrency ([string]$a.Currency) -ToCurrency ([string]$q.Currency))
    }
    $ot = Get-OwnTarget $Sym
    if ($null -ne $ot) { $levels += [double](Convert-CurrencyValue -Amount ([double]$ot.Price) -FromCurrency ([string]$ot.Currency) -ToCurrency ([string]$q.Currency)) }
    $f.Near = Get-NearestDistancePct -Price $px -Levels ([double[]]$levels)
    $pf = $script:Portfolio[$Sym]
    if ($null -ne $pf -and [double]$pf.Shares -gt 0 -and [double]$pf.AvgPrice -gt 0) {
        $avg = [double](Convert-CurrencyValue -Amount ([double]$pf.AvgPrice) -FromCurrency ([string]$pf.Currency) -ToCurrency ([string]$q.Currency))
        if ($avg -gt 0) { $f.TotalPct = ($px / $avg - 1.0) * 100.0 }
    }
    return $f
}

function Set-RowRuleColor {
    param($Row, [string]$Sym, $Rules)
    $hit = Get-MatchingColorRule -Rules $Rules -Facts (Get-RuleFacts $Sym)
    if ($null -eq $hit) { return }
    $rgb = ConvertFrom-HexColor ([string]$hit.Color)
    if ($null -eq $rgb) { return }
    $Row.DefaultCellStyle.BackColor = Get-BlendColor -A ([System.Drawing.Color]::FromArgb($rgb[0], $rgb[1], $rgb[2])) -B $script:Pal.Card -T 0.24
    $first = $Row.Cells[0]
    if (-not $first.ToolTipText) { $first.ToolTipText = (Tr "Farbregel:") + " " + [string]$hit.Name }
}

# ==============================================================================
# own columns of the watchlist
# ==============================================================================
function Get-OwnTarget {
    param([string]$Sym)
    $all = $script:Config.OwnTargets
    if ($null -eq $all) { return $null }
    $p = $all.PSObject.Properties[$Sym]
    if ($null -eq $p -or $null -eq $p.Value -or [double]$p.Value.Price -le 0) { return $null }
    return $p.Value
}

function Set-OwnTarget {
    # Price 0 removes the target
    param([string]$Sym, [double]$Price, [string]$Currency)
    $all = $script:Config.OwnTargets
    if ($null -eq $all) { $all = [PSCustomObject]@{}; $script:Config.OwnTargets = $all }
    if ($Price -le 0) { $all.PSObject.Properties.Remove($Sym) }
    else { $all | Add-Member -NotePropertyName $Sym -NotePropertyValue ([PSCustomObject]@{ Price = $Price; Currency = $Currency }) -Force }
    Save-Config
}

function Show-OwnTargetDialog {
    param([string]$Sym)
    if (-not $Sym) { return }
    $q = $script:QuoteStore[$Sym]
    $old = Get-OwnTarget $Sym
    $cur = if ($null -ne $old) { [string]$old.Currency } elseif ($null -ne $q) { [string]$q.Currency } else { Get-PriceCurrency $Sym }
    $val = if ($null -ne $old) { ([double]$old.Price).ToString("0.########") } else { "" }
    $txt = Read-TextInput -Title ((Tr "Zielkurs") + " " + $Sym) -Prompt ((Tr "Eigener Zielkurs in") + " $cur " + (Tr "(leer = entfernen)")) -Value $val -Validate {
        param($t) if ($t.Trim() -and -not (Test-DecimalInput $t)) { "Bitte eine Zahl eingeben." } else { "" }
    }
    if ($null -eq $txt) { return }
    $v = if ($txt) { Parse-DecimalInput $txt } else { 0.0 }
    Set-OwnTarget -Sym $Sym -Price $v -Currency $cur
    Refresh-WatchlistAndAlerts
}

function Add-WatchlistExtras {
    # fills the v7.8 columns and applies the colour rules (called after the rows are built)
    $cols = @("OwnTgt", "AlertDist", "Note", "DayBase") | Where-Object { $null -ne $dgvWatchlist.Columns[$_] -and $dgvWatchlist.Columns[$_].Visible }
    $rules = @(Get-ColorRules | Where-Object { [bool]$_.On })
    if (@($cols).Count -eq 0 -and $rules.Count -eq 0) { return }
    $base = [string]$script:Config.Currency
    foreach ($row in $dgvWatchlist.Rows) {
        $sym = ([string]$row.Cells[0].Value).Trim().ToUpper()
        if (-not $sym -or [string]$row.Tag -eq "skel") { continue }
        $q = $script:QuoteStore[$sym]
        if ($null -eq $q) { continue }
        if ($cols -contains "OwnTgt") {
            $row.Cells["OwnTgt"].Value = "-"
            $ot = Get-OwnTarget $sym
            if ($null -ne $ot) {
                $tq = [double](Convert-CurrencyValue -Amount ([double]$ot.Price) -FromCurrency ([string]$ot.Currency) -ToCurrency ([string]$q.Currency))
                $dist = if ([double]$q.Price -gt 0) { ($tq / [double]$q.Price - 1.0) * 100.0 } else { 0.0 }
                $row.Cells["OwnTgt"].Value = "{0:N2} {1} ({2:+0.0;-0.0;0.0}%)" -f [double]$ot.Price, $ot.Currency, $dist
                $row.Cells["OwnTgt"].ToolTipText = Tr "Abstand vom aktuellen Kurs bis zum eigenen Zielkurs"
            }
        }
        if ($cols -contains "AlertDist") {
            $best = [double]::NaN
            $lv = @()
            foreach ($a in $script:Alerts) {
                if ([string]$a.Ticker -ne $sym -or [bool]$a.Triggered -or (Get-AlertKind ([string]$a.Condition)) -ne "PRICE" -or [string]$a.Currency -notmatch '^[A-Z]{3}$') { continue }
                $lv += [double](Convert-CurrencyValue -Amount ([double]$a.TargetPrice) -FromCurrency ([string]$a.Currency) -ToCurrency ([string]$q.Currency))
            }
            $best = Get-NearestDistancePct -Price ([double]$q.Price) -Levels ([double[]]$lv)
            $row.Cells["AlertDist"].Value = if ([double]::IsNaN($best)) { "-" } else { "{0:N1}%" -f $best }
            $row.Cells["AlertDist"].ToolTipText = Tr "Abstand zum nächsten aktiven Kurs-Alarm"
        }
        if ($cols -contains "Note") {
            $nt = Get-TickerNote $sym
            $row.Cells["Note"].Value = if ($nt) { Get-NoteSnippet $nt -Max 60 } else { "" }
            if ($nt) { $row.Cells["Note"].ToolTipText = $nt }
        }
        if ($cols -contains "DayBase") {
            $pc = [double]$q.PrevClose
            if ($pc -gt 0) {
                $per = [double](Convert-CurrencyValue -Amount ([double]$q.Price - $pc) -FromCurrency ([string]$q.Currency) -ToCurrency $base)
                $pf = $script:Portfolio[$sym]
                if ($null -ne $pf -and [double]$pf.Shares -gt 0) {
                    $row.Cells["DayBase"].Value = Protect-Amount -Text ("{0:+#,##0.00;-#,##0.00;0.00} {1}" -f ($per * [double]$pf.Shares), $base) -On ([bool]$script:Config.PrivacyMode)
                    $row.Cells["DayBase"].ToolTipText = Tr "Heutige Änderung deiner Position (heutiger Wechselkurs)"
                } else {
                    $row.Cells["DayBase"].Value = "{0:+#,##0.00;-#,##0.00;0.00} {1}" -f $per, $base
                    $row.Cells["DayBase"].ToolTipText = Tr "Heutige Änderung je Stück (keine Position)"
                }
                $row.Cells["DayBase"].Style.ForeColor = if ($per -ge 0) { $colGreen } else { $colRed }
            } else { $row.Cells["DayBase"].Value = "-" }
        }
        if ($rules.Count -gt 0) { Set-RowRuleColor -Row $row -Sym $sym -Rules $rules }
    }
}

function Add-PortfolioRuleColors {
    $rules = @(Get-ColorRules | Where-Object { [bool]$_.On })
    if ($rules.Count -eq 0) { return }
    foreach ($row in $dgvPortfolio.Rows) {
        $sym = ([string]$row.Cells[0].Value).Trim().ToUpper()
        if ($sym -and $script:Portfolio.ContainsKey($sym)) { Set-RowRuleColor -Row $row -Sym $sym -Rules $rules }
    }
}

# ==============================================================================
# small helpers for the editor windows
# ==============================================================================
function New-V8Button {
    # 20.2: height and colours from the shared UI rules; Role = Primary for the one main action of a window
    param($Parent, [string]$Text, [int]$X, [int]$Y, [int]$W, [string]$Role = "Secondary")
    $b = New-Object System.Windows.Forms.Button
    $b.SetBounds($X, $Y, $W, (UiPx ButtonH)); $b.Text = $Text
    Set-UiButtonRole -Btn $b -Role $Role
    $Parent.Controls.Add($b)
    return $b
}

function New-V8Label {
    param($Parent, [string]$Text, [int]$X, [int]$Y, [int]$W, [int]$H = 0, [switch]$Muted)
    $l = New-Object System.Windows.Forms.Label
    if ($H -le 0) { $H = UiPx LabelH }
    $l.SetBounds($X, $Y, $W, $H); $l.Text = $Text
    $l.ForeColor = if ($Muted) { $script:Pal.Muted } else { $script:Pal.Text }
    $Parent.Controls.Add($l)
    return $l
}

function New-V8Text {
    param($Parent, [string]$Value, [int]$X, [int]$Y, [int]$W)
    $t = New-Object System.Windows.Forms.TextBox
    $t.SetBounds($X, $Y, $W, (UiPx InputH)); $t.Text = $Value
    $t.BackColor = $script:Pal.Input; $t.ForeColor = $script:Pal.Text; $t.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $Parent.Controls.Add($t)
    return $t
}

function New-V8Combo {
    param($Parent, [string[]]$Items, [string]$Selected, [int]$X, [int]$Y, [int]$W)
    $c = New-ThemedCombo   # 20.3.2: themed like the main window (the plain one stayed white in dark themes)
    $c.SetBounds($X, $Y, $W, (UiPx InputH)); $c.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
    $c.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat; $c.BackColor = $script:Pal.Input; $c.ForeColor = $script:Pal.Text
    foreach ($i in @($Items)) { [void]$c.Items.Add($i) }
    $ix = $c.Items.IndexOf($Selected)
    if ($c.Items.Count -gt 0) { $c.SelectedIndex = [math]::Max(0, $ix) }
    $Parent.Controls.Add($c)
    return $c
}

function New-V8Grid {
    param($Parent, [int]$X, [int]$Y, [int]$W, [int]$H, [switch]$Editable)
    $g = New-Object System.Windows.Forms.DataGridView
    $g.SetBounds($X, $Y, $W, $H)
    Style-DataGrid -Grid $g
    $g.AutoSizeColumnsMode = [System.Windows.Forms.DataGridViewAutoSizeColumnsMode]::Fill
    if ($Editable) {
        $g.ReadOnly = $false
        $g.SelectionMode = [System.Windows.Forms.DataGridViewSelectionMode]::CellSelect
        $g.EditMode = [System.Windows.Forms.DataGridViewEditMode]::EditOnEnter
    }
    $Parent.Controls.Add($g)
    return $g
}

function Add-V8Column {
    # Kind: text / check / combo
    param($Grid, [string]$Name, [string]$Header, [int]$Weight, [string]$Kind = "text", [string[]]$Items = @(), [switch]$ReadOnly)
    $col = switch ($Kind) {
        "check" { New-Object System.Windows.Forms.DataGridViewCheckBoxColumn }
        "combo" { $cc = New-Object System.Windows.Forms.DataGridViewComboBoxColumn; foreach ($i in $Items) { [void]$cc.Items.Add($i) }; $cc.FlatStyle = [System.Windows.Forms.FlatStyle]::Flat; $cc }
        default { New-Object System.Windows.Forms.DataGridViewTextBoxColumn }
    }
    $col.Name = $Name; $col.HeaderText = Tr $Header; $col.FillWeight = [float]$Weight
    $col.SortMode = [System.Windows.Forms.DataGridViewColumnSortMode]::NotSortable
    [void]$Grid.Columns.Add($col)
    if ($ReadOnly) { $Grid.Columns[$Name].ReadOnly = $true }
}

# ==============================================================================
# colour rule editor
# ==============================================================================
function Show-ColorRulesDialog {
    $dlg = New-DialogForm -Title "Farbregeln" -W (S 820) -H (S 420) -Key "ColorRules"
    [void](New-V8Label $dlg (Tr "Die erste passende, eingeschaltete Regel färbt die Zeile (Watchlist und Portfolio). Farbe als #RRGGBB, Doppelklick öffnet die Farbwahl.") (S 12) (S 10) (S 796) -Muted)
    $g = New-V8Grid $dlg (S 12) (S 34) (S 796) (S 324) -Editable
    $fields = Get-ColorRuleFields
    $names = @($fields.Values | ForEach-Object { Tr $_ })
    Add-V8Column $g "On" "An" 30 "check"
    Add-V8Column $g "Name" "Name" 150
    Add-V8Column $g "Field" "Wert" 200 "combo" $names
    Add-V8Column $g "Op" "Vergleich" 60 "combo" @(">=", "<=")
    Add-V8Column $g "Value" "Zahl" 60
    Add-V8Column $g "Color" "Farbe" 70
    $script:RuleCtl = @{ Dlg = $dlg; Grid = $g; Keys = @($fields.Keys); Names = $names }
    $script:RuleCtl.Add = {
        param($r)
        $ix = [array]::IndexOf([string[]]$script:RuleCtl.Keys, [string]$r.Field)
        $i = $script:RuleCtl.Grid.Rows.Add([bool]$r.On, [string]$r.Name, $script:RuleCtl.Names[[math]::Max(0, $ix)], [string]$r.Op, ([double]$r.Value).ToString("0.####"), [string]$r.Color)
        $script:RuleCtl.Grid.Rows[$i].Tag = [string]$r.Id
        Update-RuleSwatch $script:RuleCtl.Grid.Rows[$i]
    }
    foreach ($r in (Get-ColorRules)) { & $script:RuleCtl.Add $r }
    $g.Add_DataError({ param($sender, $e) $e.ThrowException = $false })
    $g.Add_CellEndEdit({ param($sender, $e) Update-RuleSwatch $sender.Rows[$e.RowIndex] })
    $g.Add_CellDoubleClick({
        param($sender, $e)
        if ($e.RowIndex -lt 0 -or $sender.Columns[$e.ColumnIndex].Name -ne "Color") { return }
        $sender.EndEdit() | Out-Null
        $hex = Select-HexColor -Current ([string]$sender.Rows[$e.RowIndex].Cells["Color"].Value)
        if ($hex) { $sender.Rows[$e.RowIndex].Cells["Color"].Value = $hex; Update-RuleSwatch $sender.Rows[$e.RowIndex] }
    })
    $bNew = New-V8Button $dlg (Tr "Neue Regel") (S 12) (S 378) (S 110)
    $bDel = New-V8Button $dlg (Tr "Löschen") (S 128) (S 378) (S 90)
    $bStd = New-V8Button $dlg (Tr "Vorlagen wiederherstellen") (S 224) (S 378) (S 190)
    $bOk  = New-V8Button $dlg (Tr "Speichern") (S 608) (S 378) (S 96)
    $bNo  = New-V8Button $dlg (Tr "Abbrechen") (S 712) (S 378) (S 96)
    $bNo.DialogResult = [System.Windows.Forms.DialogResult]::Cancel; $dlg.CancelButton = $bNo
    $bNew.Add_Click({ & $script:RuleCtl.Add (New-ColorRule ([Guid]::NewGuid().ToString("N")) (Tr "Eigene Regel") "DayPct" ">=" 5 "#38BDF8" $true) })
    $bDel.Add_Click({ $c = $script:RuleCtl.Grid.CurrentCell; if ($null -ne $c) { $script:RuleCtl.Grid.Rows.RemoveAt($c.RowIndex) } })
    $bStd.Add_Click({ $script:RuleCtl.Grid.Rows.Clear(); foreach ($r in (Get-DefaultColorRules)) { & $script:RuleCtl.Add $r } })
    $bOk.Add_Click({
        $gr = $script:RuleCtl.Grid
        [void]$gr.EndEdit()
        $out = @()
        foreach ($row in $gr.Rows) {
            $raw = [string]$row.Cells["Value"].Value
            if (-not (Test-DecimalInput $raw) -or $null -eq (ConvertFrom-HexColor ([string]$row.Cells["Color"].Value))) {
                Show-InfoBox ((Tr "Zahl oder Farbe ungültig in Regel:") + " " + [string]$row.Cells["Name"].Value) (Tr "Farbregeln")
                return
            }
            $ix = [array]::IndexOf([string[]]$script:RuleCtl.Names, [string]$row.Cells["Field"].Value)
            $out += New-ColorRule ([string]$row.Tag) ([string]$row.Cells["Name"].Value) $script:RuleCtl.Keys[[math]::Max(0, $ix)] ([string]$row.Cells["Op"].Value) (Parse-DecimalInput $raw) ([string]$row.Cells["Color"].Value).Trim() ([bool]$row.Cells["On"].Value)
        }
        $script:Config.ColorRules = @($out)
        Save-Config
        $script:RuleCtl.Dlg.Close()
        Refresh-WatchlistAndAlerts
        if ($viewPortfolio.Visible) { Refresh-PortfolioGrid }
    })
    [void]$dlg.ShowDialog($form)
    $dlg.Dispose()
    $script:RuleCtl = $null
}

function Update-RuleSwatch {
    param($Row)
    $rgb = ConvertFrom-HexColor ([string]$Row.Cells["Color"].Value)
    if ($null -eq $rgb) { return }
    $c = [System.Drawing.Color]::FromArgb($rgb[0], $rgb[1], $rgb[2])
    $st = $Row.Cells["Color"].Style
    $st.BackColor = $c; $st.SelectionBackColor = $c
    $fgRgb = Get-ReadableTextRgb -Rgb @([int]$c.R, [int]$c.G, [int]$c.B)   # 20.2: shared contrast rule
    $fg = [System.Drawing.Color]::FromArgb($fgRgb[0], $fgRgb[1], $fgRgb[2])
    $st.ForeColor = $fg; $st.SelectionForeColor = $fg
}

function Select-HexColor {
    param([string]$Current)
    if ($script:SmokeMode) { return "" }
    $cd = New-Object System.Windows.Forms.ColorDialog
    $cd.FullOpen = $true
    $rgb = ConvertFrom-HexColor $Current
    if ($null -ne $rgb) { $cd.Color = [System.Drawing.Color]::FromArgb($rgb[0], $rgb[1], $rgb[2]) }
    $out = ""
    if ($cd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { $out = ConvertTo-HexColor $cd.Color.R $cd.Color.G $cd.Color.B }
    $cd.Dispose()
    return $out
}

# ==============================================================================
# own themes
# ==============================================================================
function Set-ThemeByName {
    param([string]$Name)
    $script:Config.Theme = $Name
    Save-Config
    Apply-ThemeToAllControls
    Update-AllUiViews
}

function Save-CustomTheme {
    param($Theme)
    $list = @(@($script:Config.CustomThemes) | Where-Object { $null -ne $_ -and [string]$_.Name -ne [string]$Theme.Name })
    $script:Config.CustomThemes = @($list) + @($Theme)
    Save-Config
}

function Get-ThemeHexColors {
    # the colours of the current theme as hex values (starting point of the editor)
    $out = [ordered]@{}
    foreach ($k in (Get-ThemeColorKeys).Keys) { $c = $script:Pal[$k]; $out[$k] = ConvertTo-HexColor $c.R $c.G $c.B }
    return $out
}

function Show-ThemeEditor {
    $dlg = New-DialogForm -Title "Eigenes Theme" -W (S 520) -H (S 540) -Key "ThemeEditor"
    $cur = Get-CustomTheme ([string]$script:Config.Theme)
    $base = if ($null -ne $cur) { [string]$cur.Base } else { [string]$script:Config.Theme }
    $nm = if ($null -ne $cur) { [string]$cur.Name } else { Tr "Mein Theme" }
    [void](New-V8Label $dlg (Tr "Name") (S 12) (S 14) (S 60))
    $tName = New-V8Text $dlg $nm (S 80) (S 10) (S 190)
    [void](New-V8Label $dlg (Tr "Basis") (S 290) (S 14) (S 50))
    $cBase = New-V8Combo $dlg (Get-ThemeNames) $base (S 346) (S 10) (S 160)
    $g = New-V8Grid $dlg (S 12) (S 46) (S 496) (S 392)
    Add-V8Column $g "Part" "Bereich" 160
    Add-V8Column $g "Color" "Farbe (Klick = wählen)" 110
    $colors = Get-ThemeHexColors
    $labels = Get-ThemeColorKeys
    foreach ($k in $labels.Keys) {
        $i = $g.Rows.Add((Tr $labels[$k]), $colors[$k])
        $g.Rows[$i].Tag = $k
        Update-RuleSwatch $g.Rows[$i]
    }
    $g.Add_CellClick({
        param($sender, $e)
        if ($e.RowIndex -lt 0 -or $sender.Columns[$e.ColumnIndex].Name -ne "Color") { return }
        $hex = Select-HexColor -Current ([string]$sender.Rows[$e.RowIndex].Cells["Color"].Value)
        if ($hex) { $sender.Rows[$e.RowIndex].Cells["Color"].Value = $hex; Update-RuleSwatch $sender.Rows[$e.RowIndex] }
    })
    $script:ThemeCtl = @{ Dlg = $dlg; Grid = $g; Name = $tName; Base = $cBase }
    $script:ThemeCtl.Read = {
        $cols = [ordered]@{}
        foreach ($row in $script:ThemeCtl.Grid.Rows) { $cols[[string]$row.Tag] = [string]$row.Cells["Color"].Value }
        return (ConvertFrom-ThemeData ([PSCustomObject]@{ Name = $script:ThemeCtl.Name.Text; Base = [string]$script:ThemeCtl.Base.SelectedItem; Colors = $cols }))
    }
    [void](New-V8Label $dlg (Tr "Gewinn- und Verlustfarben stellst du in den Einstellungen ein.") (S 12) (S 444) (S 496) -Muted)
    $bSave = New-V8Button $dlg (Tr "Speichern und anwenden") (S 12) (S 468) (S 190)
    $bExp = New-V8Button $dlg (Tr "Exportieren ...") (S 208) (S 468) (S 140)
    $bImp = New-V8Button $dlg (Tr "Importieren ...") (S 354) (S 468) (S 154)
    $bDel = New-V8Button $dlg (Tr "Dieses Theme löschen") (S 12) (S 502) (S 190)
    $bNo = New-V8Button $dlg (Tr "Schließen") (S 412) (S 502) (S 96)
    $bNo.DialogResult = [System.Windows.Forms.DialogResult]::Cancel; $dlg.CancelButton = $bNo
    $bSave.Add_Click({
        $t = & $script:ThemeCtl.Read
        if ($null -eq $t) { Show-InfoBox (Tr "Bitte einen eigenen Namen eingeben (höchstens 30 Zeichen, nicht der Name eines eingebauten Themes).") (Tr "Eigenes Theme"); return }
        Save-CustomTheme $t
        Set-ThemeByName ([string]$t.Name)
        $script:ThemeCtl.Dlg.Close()
    })
    $bExp.Add_Click({
        $t = & $script:ThemeCtl.Read
        if ($null -eq $t) { Show-InfoBox (Tr "Bitte erst einen eigenen Namen eingeben.") (Tr "Eigenes Theme"); return }
        $sfd = New-Object System.Windows.Forms.SaveFileDialog
        $sfd.Filter = "Theme (*.twtheme.json)|*.twtheme.json"
        $sfd.FileName = (($t.Name -replace '[^\w\-]+', '_') + ".twtheme.json")
        if ($sfd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { Save-JsonState -Path $sfd.FileName -Data $t; Set-TransientStatus (Tr "Theme exportiert") 3 }
        $sfd.Dispose()
    })
    $bImp.Add_Click({
        $ofd = New-Object System.Windows.Forms.OpenFileDialog
        $ofd.Filter = "Theme (*.json)|*.json"
        if ($ofd.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            $t = $null
            try { if ((Get-Item $ofd.FileName).Length -lt 65536) { $t = ConvertFrom-ThemeData ([System.IO.File]::ReadAllText($ofd.FileName) | ConvertFrom-Json) } } catch { $t = $null }
            if ($null -eq $t) { Show-InfoBox (Tr "Die Datei ist kein gültiges Theme.") (Tr "Eigenes Theme") }
            else { Save-CustomTheme $t; Set-ThemeByName ([string]$t.Name); $script:ThemeCtl.Dlg.Close() }
        }
        $ofd.Dispose()
    })
    $bDel.Add_Click({
        $n = $script:ThemeCtl.Name.Text.Trim()
        $ct = Get-CustomTheme $n
        if ($null -eq $ct) { return }
        if (-not (Confirm-Action -Text ((Tr "Theme löschen:") + " " + $n + "?") -Title (Tr "Eigenes Theme"))) { return }
        $script:Config.CustomThemes = @(@($script:Config.CustomThemes) | Where-Object { $null -ne $_ -and [string]$_.Name -ne $n })
        if ([string]$script:Config.Theme -eq $n) { Set-ThemeByName ([string]$ct.Base) } else { Save-Config }
        $script:ThemeCtl.Dlg.Close()
    })
    [void]$dlg.ShowDialog($form)
    $dlg.Dispose()
    $script:ThemeCtl = $null
}

# ==============================================================================
# column sets (watchlist + portfolio), switchable by name, per layout / group
# ==============================================================================
function Get-ColumnSets { return @(@($script:Config.ColumnSets) | Where-Object { $null -ne $_ -and $_.Name }) }

function Save-ColumnSet {
    param([string]$Name)
    $set = [PSCustomObject]@{ Name = $Name; Watch = @(ConvertTo-GridLayout @($dgvWatchlist.Columns)); Portfolio = @(ConvertTo-GridLayout @($dgvPortfolio.Columns)) }
    $script:Config.ColumnSets = @(@(Get-ColumnSets | Where-Object { [string]$_.Name -ne $Name })) + @($set)
    $script:ActiveColumnSet = $Name
    Save-Config
}

function Set-GridLayoutItems {
    param($Grid, [string]$Key, $Items)
    if (@($Items).Count -eq 0) { return }
    $gl = $script:Config.GridLayouts
    if ($null -eq $gl) { $gl = [PSCustomObject]@{}; $script:Config.GridLayouts = $gl }
    $gl | Add-Member -NotePropertyName $Key -NotePropertyValue @($Items) -Force
    $script:GridLayoutSig.Remove($Key)
    Restore-GridLayout -Grid $Grid -Key $Key
}

function Use-ColumnSet {
    param([string]$Name)
    $set = @(Get-ColumnSets | Where-Object { [string]$_.Name -eq $Name }) | Select-Object -First 1
    if ($null -eq $set) { return $false }
    Set-GridLayoutItems -Grid $dgvWatchlist -Key ([string]$dgvWatchlist.Tag) -Items $set.Watch
    Set-GridLayoutItems -Grid $dgvPortfolio -Key ([string]$dgvPortfolio.Tag) -Items $set.Portfolio
    $script:ActiveColumnSet = $Name
    Save-Config
    Refresh-WatchlistAndAlerts
    if ($viewPortfolio.Visible) { Refresh-PortfolioGrid }
    return $true
}

function Set-ColumnSetLink {
    # Key "Layout:Terminal" or "Group:Tech"; Name "" removes the link
    param([string]$Key, [string]$Name)
    $m = $script:Config.ColumnSetMap
    if ($null -eq $m) { $m = [PSCustomObject]@{}; $script:Config.ColumnSetMap = $m }
    if ($Name) { $m | Add-Member -NotePropertyName $Key -NotePropertyValue $Name -Force } else { $m.PSObject.Properties.Remove($Key) }
    Save-Config
}

function Update-LinkedColumnSet {
    # a linked watchlist group wins over a linked layout
    $m = $script:Config.ColumnSetMap
    if ($null -eq $m -or @($m.PSObject.Properties).Count -eq 0) { return }
    foreach ($k in @(("Group:" + [string]$script:Config.WatchGroup), ("Layout:" + [string]$script:Config.Layout))) {
        $p = $m.PSObject.Properties[$k]
        if ($null -eq $p -or -not [string]$p.Value) { continue }
        if ([string]$p.Value -ne $script:ActiveColumnSet) { [void](Use-ColumnSet ([string]$p.Value)) }
        return
    }
}

# ==============================================================================
# actions that can get an own shortcut or be a favourite
# ==============================================================================
$script:UserActions = [ordered]@{
    "refresh"     = @{ Title = "Jetzt aktualisieren"; Run = { $btnRefreshNow.PerformClick() } }
    "summary"     = @{ Title = "Zusammenfassung"; Run = { Show-SummaryDialog } }
    "calendar"    = @{ Title = "Kalender"; Run = { Show-CalendarDialog } }
    "movers"      = @{ Title = "Gewinner / Verlierer"; Run = { Show-MoversDialog } }
    "analysis"    = @{ Title = "Analyse"; Run = { Show-AnalysisDialog } }
    "goals"       = @{ Title = "Ziele und Kosten"; Run = { Show-GoalsCostsDialog } }
    "calculator"  = @{ Title = "Nachkauf-Rechner"; Run = { Show-PortfolioCalculator } }
    "transaction" = @{ Title = "Transaktion buchen"; Run = { Show-TransactionDialog -Ticker ([string]$script:Config.ActiveTicker) } }
    "history"     = @{ Title = "Transaktionshistorie"; Run = { Show-TransactionHistory } }
    "combo"       = @{ Title = "Kombinierter Alarm"; Run = { Show-ComboAlertDialog } }
    "templates"   = @{ Title = "Alarm-Vorlagen"; Run = { Show-AlertTemplatesDialog } }
    "alertlog"    = @{ Title = "Alarm-Verlauf"; Run = { Show-AlertLogDialog } }
    "privacy"     = @{ Title = "Privat-Modus"; Run = { Set-PrivacyMode (-not [bool]$script:Config.PrivacyMode) } }
    "topmost"     = @{ Title = "Immer im Vordergrund"; Run = { $btnPin.PerformClick() } }
    "theme"       = @{ Title = "Nächstes Theme"; Run = { $btnThemeCycle.PerformClick() } }
    "colorrules"  = @{ Title = "Farbregeln"; Run = { Show-ColorRulesDialog } }
    "target"      = @{ Title = "Zielkurs für den aktiven Ticker"; Run = { Show-OwnTargetDialog ([string]$script:Config.ActiveTicker).ToUpper() } }
    "pricereset"  = @{ Title = "Preisachse automatisch"; Run = { Reset-PriceScale } }
    "csvimport"   = @{ Title = "Broker-CSV importieren"; Run = { Show-CsvImportDialog } }
    "settings"    = @{ Title = "Einstellungen"; Run = { Show-SettingsDialog } }
}

function Invoke-UserAction {
    param([string]$Id)
    $a = $script:UserActions[$Id]
    if ($null -eq $a) { return }
    try { & $a.Run } catch { Write-WidgetLog "Action $Id failed: $($_.Exception.Message)" "WARN" }
}

function Get-ActionShortcut {
    param([string]$Id)
    $m = $script:Config.KeyMap
    if ($null -eq $m) { return "" }
    $p = $m.PSObject.Properties[$Id]
    if ($null -eq $p) { return "" }
    return [string]$p.Value
}

function Invoke-UserShortcut {
    # called first by the main key handler; own shortcuts win over built-in ones
    param($Sender, $E)
    $m = $script:Config.KeyMap
    if ($null -eq $m -or @($m.PSObject.Properties).Count -eq 0) { return $false }
    $text = Get-KeyShortcutText -KeyName ([string]$E.KeyCode) -Ctrl ([bool]$E.Control) -Alt ([bool]$E.Alt) -Shift ([bool]$E.Shift)
    if (-not $text) { return $false }
    # while typing, only combinations with Strg or Alt (and F-keys) count
    $ac = $Sender.ActiveControl
    $typing = ($ac -is [System.Windows.Forms.TextBox] -or $ac -is [System.Windows.Forms.ComboBox] -or $ac -is [System.Windows.Forms.ListBox])
    if ($typing -and -not ($E.Control -or $E.Alt) -and $text -notmatch '(^|\+)F\d+$') { return $false }
    foreach ($p in $m.PSObject.Properties) {
        if ([string]$p.Value -ne $text -or -not $script:UserActions.Contains($p.Name)) { continue }
        $E.Handled = $true
        $E.SuppressKeyPress = $true
        Invoke-UserAction $p.Name
        return $true
    }
    return $false
}

function Show-KeysFavoritesDialog {
    $dlg = New-DialogForm -Title "Tastenkürzel und Favoriten" -W (S 640) -H (S 560) -Key "KeysFav"
    [void](New-V8Label $dlg (Tr "Taste z. B. 'Strg+Shift+S' oder 'J'. Eigene Kürzel haben Vorrang vor den eingebauten. Favoriten stehen im Menü 'Favoriten' und im Rechtsklick auf einen Ticker.") (S 12) (S 8) (S 616) (S 34) -Muted)
    $g = New-V8Grid $dlg (S 12) (S 46) (S 616) (S 466) -Editable
    Add-V8Column $g "Action" "Aktion" 210 -ReadOnly
    Add-V8Column $g "Key" "Eigene Taste" 110
    Add-V8Column $g "Fav" "Favorit" 60 "check"
    $favs = @($script:Config.Favorites | ForEach-Object { [string]$_ })
    # favourites first, in their order
    $order = @(Select-OrderedIds -Available @($script:UserActions.Keys) -Chosen $favs -EmptyIsNone)
    $order += @($script:UserActions.Keys | Where-Object { $order -notcontains $_ })
    foreach ($id in $order) {
        $i = $g.Rows.Add((Tr $script:UserActions[$id].Title), (Get-ActionShortcut $id), [bool]($favs -contains $id))
        $g.Rows[$i].Tag = $id
    }
    $script:KeyCtl = @{ Dlg = $dlg; Grid = $g }
    $bUp = New-V8Button $dlg (Tr "Nach oben") (S 12) (S 522) (S 100)
    $bDn = New-V8Button $dlg (Tr "Nach unten") (S 118) (S 522) (S 100)
    $bOk = New-V8Button $dlg (Tr "Speichern") (S 428) (S 522) (S 96)
    $bNo = New-V8Button $dlg (Tr "Abbrechen") (S 532) (S 522) (S 96)
    $bNo.DialogResult = [System.Windows.Forms.DialogResult]::Cancel; $dlg.CancelButton = $bNo
    $script:KeyCtl.Move = {
        param([int]$Dir)
        $gr = $script:KeyCtl.Grid
        [void]$gr.EndEdit()
        if ($null -eq $gr.CurrentCell) { return }
        $i = $gr.CurrentCell.RowIndex; $j = $i + $Dir
        if ($j -lt 0 -or $j -ge $gr.Rows.Count) { return }
        $row = $gr.Rows[$i]
        $gr.Rows.RemoveAt($i)
        $gr.Rows.Insert($j, $row)
        $gr.CurrentCell = $gr.Rows[$j].Cells["Key"]
    }
    $bUp.Add_Click({ & $script:KeyCtl.Move -1 })
    $bDn.Add_Click({ & $script:KeyCtl.Move 1 })
    $bOk.Add_Click({
        $gr = $script:KeyCtl.Grid
        [void]$gr.EndEdit()
        $map = [PSCustomObject]@{}
        $used = @{}
        $fav = @()
        foreach ($row in $gr.Rows) {
            $id = [string]$row.Tag
            if ([bool]$row.Cells["Fav"].Value) { $fav += $id }
            $raw = ([string]$row.Cells["Key"].Value).Trim()
            if (-not $raw) { continue }
            $k = ConvertTo-ShortcutText $raw
            if (-not $k) { Show-InfoBox ((Tr "Diese Taste geht nicht:") + " " + $raw) (Tr "Tastenkürzel"); return }
            if ($used.ContainsKey($k)) { Show-InfoBox ((Tr "Doppelt vergeben:") + " " + $k) (Tr "Tastenkürzel"); return }
            $used[$k] = $true
            $map | Add-Member -NotePropertyName $id -NotePropertyValue $k -Force
        }
        $script:Config.KeyMap = $map
        $script:Config.Favorites = @($fav)
        Save-Config
        Update-FavoritesMenu
        $script:KeyCtl.Dlg.Close()
    })
    [void]$dlg.ShowDialog($form)
    $dlg.Dispose()
    $script:KeyCtl = $null
}

# ==============================================================================
# analysis tiles: choose and order
# ==============================================================================
function Get-KpiTileChoices {
    return [ordered]@{ "Value" = "Depotwert"; "Result" = "Ergebnis"; "Xirr" = "Rendite p.a."; "Window" = "Im Zeitraum"; "Div" = "Dividenden"
        "DivYear" = "Dividenden im Jahr"; "Unreal" = "Buchgewinn"; "Drawdown" = "Größter Rückgang"; "Vola" = "Schwankung p.a."; "Best" = "Beste Position"
        "Worst" = "Schwächste Position"; "Real" = "Realisiert"; "Bench" = "Gegen Benchmark"; "Sharpe" = "Sharpe"; "Fees" = "Gebühren" }
}

function Get-KpiTileSelection {
    # the user's tiles in their order; without a choice the first ten (two rows)
    $all = @((Get-KpiTileChoices).Keys)
    $mine = @(Select-OrderedIds -Available $all -Chosen @($script:Config.KpiTiles | ForEach-Object { [string]$_ }) -EmptyIsNone)
    if ($mine.Count -eq 0) { return @($all | Select-Object -First 10) }
    return $mine
}

function Select-KpiTiles {
    param($Tiles)
    $byId = @{}
    foreach ($t in @($Tiles)) { $byId[[string]$t.Id] = $t }
    $ids = @(Get-KpiTileSelection)
    return @($ids | Where-Object { $byId.ContainsKey($_) } | ForEach-Object { $byId[$_] })
}

function Show-KpiTilesDialog {
    param($Owner = $null)
    $sd = New-StandardDialog -Title "Kennzahlen-Kacheln" -Subtitle "Haken = anzeigen. Reihenfolge mit den Pfeilen." -W 420 -BodyH 292 -OkText "Speichern"
    $dlg = $sd.Dlg
    $dlg.TopMost = $true
    $lb = New-Object System.Windows.Forms.CheckedListBox
    $lb.SetBounds(0, 0, ($sd.Body.Width - (S 80)), (S 288)); $lb.CheckOnClick = $true
    $lb.BackColor = $script:Pal.Input; $lb.ForeColor = $script:Pal.Text; $lb.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $sd.Body.Controls.Add($lb)
    $all = Get-KpiTileChoices
    $chosen = @(Get-KpiTileSelection)
    $ids = New-Object System.Collections.Generic.List[string]
    foreach ($id in (@($chosen) + @($all.Keys | Where-Object { $chosen -notcontains $_ }))) { $ids.Add($id); [void]$lb.Items.Add((Tr $all[$id]), [bool]($chosen -contains $id)) }
    $script:KpiCtl = @{ List = $lb; Ids = $ids }
    $script:KpiCtl.Move = {
        param([int]$Dir)
        $l = $script:KpiCtl.List; $i = $l.SelectedIndex; $j = $i + $Dir
        if ($i -lt 0 -or $j -lt 0 -or $j -ge $l.Items.Count) { return }
        $txt = $l.Items[$i]; $on = $l.GetItemChecked($i); $id = $script:KpiCtl.Ids[$i]
        $l.Items.RemoveAt($i); $l.Items.Insert($j, $txt); $l.SetItemChecked($j, $on)
        $script:KpiCtl.Ids.RemoveAt($i); $script:KpiCtl.Ids.Insert($j, $id)
        $l.SelectedIndex = $j
    }
    $up = New-V8Button $sd.Body ([string][char]0x25B2) ($sd.Body.Width - (S 70)) 0 (S 70)
    $dn = New-V8Button $sd.Body ([string][char]0x25BC) ($sd.Body.Width - (S 70)) (S 34) (S 70)
    $up.Add_Click({ & $script:KpiCtl.Move -1 })
    $dn.Add_Click({ & $script:KpiCtl.Move 1 })
    if ($dlg.ShowDialog($(if ($null -ne $Owner) { $Owner } else { $form })) -eq [System.Windows.Forms.DialogResult]::OK) {
        $sel = @(for ($i = 0; $i -lt $lb.Items.Count; $i++) { if ($lb.GetItemChecked($i)) { $ids[$i] } })
        if ($sel.Count -eq 0) { $sel = @() }   # nothing ticked = back to the standard tiles
        $script:Config.KpiTiles = @($sel)
        Save-Config
        if ($null -ne $script:AnaCtl -and $null -ne $script:AnaCtl.Model) { Update-AnalysisPerf }
    }
    $dlg.Dispose()
    $script:KpiCtl = $null
}

# ==============================================================================
# profiles (e.g. work / private), switched from the menu
# ==============================================================================
function Get-ProfileSettingKeys {
    return @("Layout", "Theme", "UiStyle", "RowDensity", "WatchGroup", "PrivacyMode", "GridLayouts", "ColumnSetMap", "ColorRules", "KpiTiles", "Favorites",
             "NewsViewHidden", "NewsFilter", "ShowTrayNotifications", "PushAlerts", "TopMost", "Opacity", "TerminalShowWatch", "TerminalShowPortfolio", "TerminalChartPct")
}

function Get-UserProfiles { return @(@($script:Config.UserProfiles) | Where-Object { $null -ne $_ -and $_.Name }) }

function Save-WidgetProfile {
    param([string]$Name)
    $snap = [ordered]@{}
    foreach ($k in (Get-ProfileSettingKeys)) {
        $v = $script:Config.$k
        $snap[$k] = if ($v -is [System.Array]) { @($v) } elseif ($v -is [pscustomobject]) { Copy-ConfigValue $v } else { $v }
    }
    $prof = [PSCustomObject]@{ Name = $Name; Settings = [PSCustomObject]$snap }
    $script:Config.UserProfiles = @(@(Get-UserProfiles | Where-Object { [string]$_.Name -ne $Name })) + @($prof)
    $script:Config.ActiveProfile = $Name
    Save-Config
}

function Use-WidgetProfile {
    param([string]$Name)
    $prof = @(Get-UserProfiles | Where-Object { [string]$_.Name -eq $Name }) | Select-Object -First 1
    if ($null -eq $prof) { return $false }
    $layout = ""; $privacy = [bool]$script:Config.PrivacyMode
    foreach ($k in (Get-ProfileSettingKeys)) {
        $p = $prof.Settings.PSObject.Properties[$k]
        if ($null -eq $p) { continue }
        if ($k -eq "Layout") { $layout = [string]$p.Value; continue }
        if ($k -eq "PrivacyMode") { $privacy = [bool]$p.Value; continue }
        $v = $p.Value
        if ($k -in @("ColorRules", "KpiTiles", "Favorites", "NewsViewHidden")) { $v = @($v | Where-Object { $null -ne $_ } | ForEach-Object { Copy-ConfigValue $_ }) }
        elseif ($v -is [pscustomobject]) { $v = Copy-ConfigValue $v }
        $script:Config.$k = $v
    }
    if ([string]$script:Config.Theme -notin @(Get-AllThemeNames)) { $script:Config.Theme = "Dark" }
    $script:Config.ActiveProfile = $Name
    Save-Config
    $script:GridLayoutSig.Clear()
    $script:ActiveColumnSet = ""
    Restore-GridLayout -Grid $dgvWatchlist -Key ([string]$dgvWatchlist.Tag)
    Restore-GridLayout -Grid $dgvPortfolio -Key ([string]$dgvPortfolio.Tag)
    $form.TopMost = [bool]$script:Config.TopMost
    Apply-ThemeToAllControls
    if (-not $layout) { $layout = [string]$script:Config.Layout }
    Apply-Layout $layout
    if ($privacy -ne [bool]$script:Config.PrivacyMode) { Set-PrivacyMode $privacy }
    Update-FavoritesMenu
    Update-WatchGroupCombo
    Update-AllUiViews
    Set-TransientStatus ((Tr "Profil:") + " " + $Name) 4
    return $true
}

# ==============================================================================
# menu entries
# ==============================================================================
function Add-DynamicEntry {
    param($Parent, [string]$Text, [string]$Tag, [scriptblock]$Action, [bool]$Checked = $false)
    $mi = New-Object System.Windows.Forms.ToolStripMenuItem($Text)
    $mi.Tag = $Tag; $mi.Checked = $Checked
    $mi.Add_Click($Action)
    [void]$Parent.DropDownItems.Add($mi)
}

function Update-ColumnSetMenu {
    $m = $script:MbColumns
    $m.DropDownItems.Clear()
    foreach ($s in (Get-ColumnSets)) { Add-DynamicEntry $m ([string]$s.Name) ([string]$s.Name) { param($sender, $e) [void](Use-ColumnSet ([string]$sender.Tag)) } ([string]$s.Name -eq $script:ActiveColumnSet) }
    if ((Get-ColumnSets).Count -gt 0) { Add-BarLine $m }
    [void](Add-BarItem $m "Aktuelle Spalten speichern ..." {
        $n = Read-TextInput -Title (Tr "Spaltenset speichern") -Prompt (Tr "Name (vorhandener Name wird ersetzt):") -Value $script:ActiveColumnSet -Validate { param($t) if (-not $t.Trim() -or $t.Trim().Length -gt 30) { "1 bis 30 Zeichen." } else { "" } }
        if ($n) { Save-ColumnSet $n }
    })
    if ($script:ActiveColumnSet) {
        [void](Add-BarItem $m "Für dieses Layout merken" { Set-ColumnSetLink -Key ("Layout:" + [string]$script:Config.Layout) -Name $script:ActiveColumnSet; Set-TransientStatus (Tr "Spaltenset mit dem Layout verknüpft") 3 })
        if ([string]$script:Config.WatchGroup) {
            [void](Add-BarItem $m "Für diese Watchlist-Gruppe merken" { Set-ColumnSetLink -Key ("Group:" + [string]$script:Config.WatchGroup) -Name $script:ActiveColumnSet; Set-TransientStatus (Tr "Spaltenset mit der Gruppe verknüpft") 3 })
        }
        [void](Add-BarItem $m "Dieses Spaltenset löschen" {
            $n = $script:ActiveColumnSet
            if (-not (Confirm-Action -Text ((Tr "Spaltenset löschen:") + " " + $n + "?"))) { return }
            $script:Config.ColumnSets = @(Get-ColumnSets | Where-Object { [string]$_.Name -ne $n })
            foreach ($p in @($script:Config.ColumnSetMap.PSObject.Properties)) { if ([string]$p.Value -eq $n) { $script:Config.ColumnSetMap.PSObject.Properties.Remove($p.Name) } }
            $script:ActiveColumnSet = ""
            Save-Config
        })
    }
    [void](Add-BarItem $m "Alle Verknüpfungen entfernen" { $script:Config.ColumnSetMap = [PSCustomObject]@{}; Save-Config })
}

function Update-ThemeMenu {
    $m = $script:MbThemes
    $m.DropDownItems.Clear()
    foreach ($n in (Get-AllThemeNames)) { Add-DynamicEntry $m $n $n { param($sender, $e) Set-ThemeByName ([string]$sender.Tag) } ($n -eq [string]$script:Config.Theme) }
    Add-BarLine $m
    [void](Add-BarItem $m "Eigenes Theme ..." { Show-ThemeEditor })
}

function Update-ProfileMenu {
    $m = $script:MbProfiles
    $m.DropDownItems.Clear()
    foreach ($p in (Get-UserProfiles)) { Add-DynamicEntry $m ([string]$p.Name) ([string]$p.Name) { param($sender, $e) [void](Use-WidgetProfile ([string]$sender.Tag)) } ([string]$p.Name -eq [string]$script:Config.ActiveProfile) }
    if ((Get-UserProfiles).Count -gt 0) { Add-BarLine $m }
    [void](Add-BarItem $m "Aktuelle Ansicht als Profil speichern ..." {
        $n = Read-TextInput -Title (Tr "Profil speichern") -Prompt (Tr "Name, z. B. Arbeit oder Privat:") -Value ([string]$script:Config.ActiveProfile) -Validate { param($t) if (-not $t.Trim() -or $t.Trim().Length -gt 30) { "1 bis 30 Zeichen." } else { "" } }
        if ($n) { Save-WidgetProfile $n }
    })
    if (@(Get-UserProfiles | Where-Object { [string]$_.Name -eq [string]$script:Config.ActiveProfile }).Count -gt 0) {
        [void](Add-BarItem $m "Aktives Profil löschen" {
            $n = [string]$script:Config.ActiveProfile
            if (-not (Confirm-Action -Text ((Tr "Profil löschen:") + " " + $n + "?"))) { return }
            $script:Config.UserProfiles = @(Get-UserProfiles | Where-Object { [string]$_.Name -ne $n })
            $script:Config.ActiveProfile = ""
            Save-Config
        })
    }
}

function Update-FavoritesMenu {
    $ids = @(Select-OrderedIds -Available @($script:UserActions.Keys) -Chosen @($script:Config.Favorites | ForEach-Object { [string]$_ }) -EmptyIsNone)
    foreach ($m in @($script:MbFavorites, $miRowFavorites)) {
        if ($null -eq $m) { continue }
        $m.DropDownItems.Clear()
        foreach ($id in $ids) {
            Add-DynamicEntry $m (Tr $script:UserActions[$id].Title) $id { param($sender, $e) Invoke-UserAction ([string]$sender.Tag) }
            $m.DropDownItems[$m.DropDownItems.Count - 1].ShortcutKeyDisplayString = Get-ActionShortcut $id
        }
    }
    # only shown once there is something in it
    if ($null -ne $script:MbFavorites) { $script:MbFavorites.Available = ($ids.Count -gt 0) }
    $script:FavoriteCount = $ids.Count
}

$script:ActiveColumnSet = ""

Add-BarLine $mbView
$script:MbColumns = Add-BarItem $mbView "Spaltensets"
$script:MbThemes = Add-BarItem $mbView "Themes"
$script:MbProfiles = Add-BarItem $mbView "Profile"
[void](Add-BarItem $mbView "Farbregeln ..." { Show-ColorRulesDialog })
[void](Add-BarItem $mbView "Kennzahlen-Kacheln ..." { Show-KpiTilesDialog })
[void](Add-BarItem $mbView "Tastenkürzel und Favoriten ..." { Show-KeysFavoritesDialog })
[void](Add-BarItem $mbView "Preisachse automatisch" { Reset-PriceScale })
# placeholders so the submenus can open; the real entries are built when the menu opens
foreach ($m0 in @($script:MbColumns, $script:MbThemes, $script:MbProfiles)) { [void](Add-BarItem $m0 "-") }
$mbView.Add_DropDownOpening({ Update-ColumnSetMenu; Update-ThemeMenu; Update-ProfileMenu })

$script:MbFavorites = New-Object System.Windows.Forms.ToolStripMenuItem((Tr "Favoriten"))
$script:MenuBar.Items.Insert($script:MenuBar.Items.IndexOf($mbHelp), $script:MbFavorites)

$miRowTarget = New-Object System.Windows.Forms.ToolStripMenuItem("Zielkurs ...")
$rowMenu.Items.Insert($rowMenu.Items.IndexOf($miRowNote) + 1, $miRowTarget)
$miRowTarget.Add_Click({ Show-OwnTargetDialog $script:RowMenuSym })
$miRowFavorites = New-Object System.Windows.Forms.ToolStripMenuItem("Favoriten")
[void]$rowMenu.Items.Add($miRowFavorites)
$rowMenu.Add_Opening({ $miRowFavorites.Visible = ($script:FavoriteCount -gt 0) })
Update-FavoritesMenu
$script:CustomReady = $true
