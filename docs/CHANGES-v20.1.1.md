# v20.1.1 – Handel (Lernen)

Das frühere Intraday-Fenster ist jetzt das allgemeine Lernfenster **Handel (Lernen)** (Menü oder Befehl `HANDEL`; `INTRA` geht weiter). Es gibt weiterhin **keine Orderfunktion und keine Signale**.

## Neu
- **Wochen- und Monatslinien:** Wochenhoch/-tief, Monatshoch/-tief und Vormonatshoch/-tief als Linien und in der Tabelle. Alarm nur für die abgeschlossenen Vorperioden (Vorwoche, Vormonat); laufende Extreme ändern sich ständig.
- **Chart aufgeräumt:** Etiketten überlappen nicht mehr (halbtransparenter Hintergrund, fünf Spalten); einzelne Kerzen ohne Volumen mit riesiger Spanne (Fehlkurse) werden in der Wochenansicht ausgeblendet; die Monatsskala wird nicht mehr von weit entfernten Linien gestaucht; die letzte Monatskerze wird aus den Live-Kerzen des Tages gebaut.
- **Werte hinzufügen:** Rechtsklick auf die Symbolliste, "Aus Depot / Beobachtung hinzufügen ..." (bis zu 10 Werte).
- **ATR-Stop:** Im Rechner Feld "Stop-Abstand in ATR" und Knopf "Stop aus ATR setzen" (ATR(14) der letzten abgeschlossenen Tage; Long: Einstieg minus, Short: plus).
- **Setup-Vorlagen:** Knopf "Setup-Vorlage ..." trägt das Setup ein und ergänzt die Checkliste um Punkte der Vorlage (Ausbruch, Rücksetzer, Gap und weiter, VWAP zurückerobert, Umkehr). Die Trefferquote je Setup steht wie bisher in der Auswertung.
- **Termine im Chart:** Quartalszahlen, Ex-Tag und Zahltag als gepunktete senkrechte Linien in Woche und Monat.
- **Trendlinien und Marken** erscheinen auch in Woche und Monat; eigene Marken-Linien und die Replay-Position als Überlagerung.
- **Replay als Woche:** Auswahl "Tag / Woche" im Replay: die vier Handelstage davor stehen komplett im Chart, der gewählte Tag läuft Kerze für Kerze. (Archiv hat 5-Minuten-Kerzen.)

## Hinweis
Die Oberfläche wurde nur per Syntaxprüfung, Pester-Tests und CI geprüft, nicht auf Windows von Hand.
