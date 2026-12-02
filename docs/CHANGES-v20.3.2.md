# v20.3.2 – Korrekturen nach den Bildschirmfotos (2026-12-02)

Aus deinen Fotos von 20.3.1 (100 % Skalierung, Dark, Graphite, Light).

| Gesehen | Ursache | Behoben |
|---|---|---|
| Auswahllisten im Fenster Handel (Instrument, Richtung, Gebührenprofil, Übungs-Trades, Eröffnungsspanne) und "10s" oben im Hauptfenster weiß im dunklen Design | Normale Windows-Liste statt der Design-Liste | Alle nutzen jetzt die Design-Liste wie Depot und Sortierung |
| Spalte "Abstand" zeigt "+37,..." | Spalte zu schmal | Breiter (Name und Kurs etwas schmaler) |
| Knopf "Nachkauf-Rechner" schwarz im Design Light | Behielt beim Designwechsel die Farbe des alten Designs | Wird beim Designwechsel neu eingefärbt |
| Dashboard, Aufteilung: Klumpen-Hinweis liegt über dem Ring | Ring nutzte die volle Höhe | Ring lässt unten Platz für den Hinweis |
| Einstellungen, Daten: Hinweis "Datenquelle ..." rechts abgeschnitten | Feste einzeilige Höhe | Hinweise bekommen so viele Zeilen, wie der Text braucht |

## Nicht getestet
Nur Syntaxprüfung, Pester und CI, nicht von Hand auf Windows.
