# v20.10 – Starttempo (2026-12-05)

Ausgangslage (Messwerte `v20.8-etappe1-messwerte.md`, `startup-times.log`): 8,5 s bis zum Fenster auf dem Arbeits-PC, 10,7 bis 35 s auf dem privaten PC. Der Rest ist schon lange optimiert (C#-Typen aus einer zwischengespeicherten DLL, ein Layout-Durchgang für alle Farben, seltene Teile erst beim Gebrauch).

## Neu
| Was | Wirkung |
|---|---|
| Fünf Teile des Rechenkerns (`07-Report`, `08-Import`, `09-Alerts`, `10-News`, `13-Trading`) werden beim Start **nicht mehr eingelesen**. Ein Platzhalter mit gleichem Funktionsnamen lädt den Teil beim ersten Aufruf; danach läuft der Aufhol-Timer im Hintergrund (ein Teil pro Sekunde) | ca. 0,3 bis 0,5 s weniger bis zum Fenster |
| Speicherort: Das Widget erkennt, ob es auf einem **Netzlaufwerk** oder UNC-Pfad liegt. Das Log (`Startup: Speicherort ...`) und HEALTH ("Speicherort") sagen es und raten zur lokalen Kopie. Es wird **nichts kopiert** | Messen und Empfehlen, wie gewünscht |
| Kein Ersatz: `TW_NO_LAZY=1` (Umgebungsvariable) schaltet das Nachladen aus, falls etwas hakt | Notausgang |

## Nicht gemacht (bewusst)
Charts, News und Dialoge erst beim ersten Gebrauch laden: ChartRender und ChartViews bauen das Hauptfenster (über 1000 Anweisungen für Bedienelemente) und werden gleich beim Start gebraucht; ein Nachladen brächte nichts und wäre riskant ohne Bildschirmprüfung. Dialoge (`09-Dialogs`), Analyse, Handel und Positions-Chart sind schon seit 17.1 / 20.4 lazy.

## Prüfen (David)
Start auf dem Arbeits-PC messen (`startup-times.log`, Ziel unter 8 s) und im Log nach "core part ... loaded on demand" schauen.

## Nicht getestet
CI (Pester inkl. Test, dass nur reine Funktionsdateien lazy sind) und ein Lauf des Platzhalter-Mechanismus unter PowerShell 7.
