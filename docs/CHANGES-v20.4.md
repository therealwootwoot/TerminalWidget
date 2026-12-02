# v20.4 – Rechenkern aufgeteilt (2026-12-02)

Erster Schritt aus "größere Verbesserungen" (Reihenfolge: Aufteilung, dann Swing-Modus, dann Datenquellen).

## Was sich ändert
| Bereich | Vorher | Jetzt |
|---|---|---|
| Rechenkern | Eine Datei `TerminalWidget.Core.ps1`, 10.400 Zeilen, nach Version sortiert | 13 Dateien im neuen Ordner `core\`, nach Thema (Markt, Format, Daten, Analyse, Chart, Depot, Report, Import, Alarme, News, UI-Logik, System, Handel). `TerminalWidget.Core.ps1` lädt sie nur noch der Reihe nach |
| Dialoge (`ui\09-Dialogs.ps1`, 2.244 Zeilen) | Beim Start geladen | Beim ersten Öffnen eines Dialogs geladen (wie Analyse, System, Handel); nach dem Start im Hintergrund |
| Startzeit-Log | Zeit je UI-Teil | Zusätzlich Zeit je Rechenkern-Teil (`widget.log`, Zeile "core parts", und HEALTH "Startzeit Rechenkern") |
| Start per `.bat` | Prüft Widget und Core | Prüft auch den Ordner `core` |

## Warum das sicher ist
- Alle 534 Funktionen sind Zeichen für Zeichen dieselben wie vorher; nur ihr Ort hat sich geändert. Geprüft, indem die alte und die neue Fassung geladen und alle Funktionstexte verglichen wurden (0 Unterschiede).
- Die Teile werden auf oberster Ebene geladen, also im selben Bereich wie vorher. Variablen und Aufrufe verhalten sich gleich.
- Neue Pester-Tests: jeder Teil wird geladen, jede Datei in `core\` ist eingetragen, Kerndateien enthalten nur Funktionen und einzeilige Startwerte, keine Funktion ist doppelt, später geladene Teile überschreiben keine fremde Funktion.

## Zum Startzeit-Ziel
Die Aufteilung selbst macht den Start nicht schneller (gleich viel Code). Gewinn kommt nur aus den nachgeladenen Dialogen. Nach den Logs von 18.0 liegt die meiste Zeit in den UI-Teilen, die beim Start Fenster und Charts bauen (04, 05, 12-Shell) und beim Design-Anwenden. Mit den neuen Zeiten je Teil lässt sich der nächste Schritt gezielt planen.

## Beim Kopieren
Den neuen Ordner `core` zusammen mit `ui` und den Skripten kopieren. Fehlt er, meldet der Start das.

## Nicht getestet
Syntaxprüfung, Pester und CI (Windows PowerShell 5.1 und 7); nicht von Hand auf Windows.
