# v20.9 – Abnahme 20.4 bis 20.8 (2026-12-05)

Ausgewertet wurden `widget.log` und `startup-times.log` von David (Läufe vom 04.12. und 05.12.2026, v20.8). Bildschirmprüfungen macht David selbst.

## Befund aus dem Log
| Befund | Folge |
|---|---|
| Keine Fehler seit v20.8 (die 642 `DrawLine`-Fehler stammen alle vom 24.11., v4.x) | keine Korrektur |
| "UI-Stall" von mehreren Stunden nach Ruhezustand des Rechners | Lücken über 60 s stehen jetzt als INFO "Ruhezustand oder Sperre", nicht mehr als WARN-Hänger |
| Zwei Quellen "News: news.google.com" in der Datenquellen-Ansicht | beide bleiben (Entscheidung David); sie heißen jetzt nach der Suche, z. B. "News: Google (cash.ch)" |
| Start 10,7 bis 35 s auf dem privaten PC; einmal 10 s für 10-Palette und 12-Shell (Erststart, Antivirus) | Thema von 20.10 |

## Nicht getestet
CI (Pester) nur. Von Hand: Datenquellen-Ansicht nach 15 Minuten.
