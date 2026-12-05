# v20.8 – Datenquellen im Blick (2026-12-02)

Dritter Schritt aus "größere Verbesserungen".

## Was es schon gab (vor 20.8)
Beim Durchsehen des Codes zeigte sich, dass ein Teil des Plans schon da ist: Yahoo fällt von query1 auf query2 zurück (und merkt sich, welcher Server zuletzt ging), bei HTTP 429 wartet das Widget mit wachsendem Abstand, News-Feeds mit 403 (z. B. finanzen.ch) werden pausiert statt das Log zu füllen, alte Kurse werden gelb/rot markiert, und fehlende Yahoo-Verläufe kommen von Twelve Data oder Finnhub. Was fehlte, war ein Überblick.

## Neu
| Wo | Was |
|---|---|
| ? > Datenquellen (QUELLEN) ... | Für jede Quelle seit dem Start: Antworten ok, Fehler, wann zuletzt ok, letzter Fehler, wie oft hintereinander und seit wann. Gestörte Quellen stehen oben. Quellen: Yahoo Kurse (query1 und query2 getrennt), Yahoo Suche, Yahoo Profil und Termine, Twelve Data, Finnhub, jeder News-Feed nach Seite, Handy-Push, Update-Prüfung |
| HEALTH | Neue Zeile "Datenquellen": Warnung, wenn eine Quelle 3-mal oder öfter hintereinander fehlschlug |
| Diagnose (DIAG) | Enthält zusätzlich `datenquellen.txt` |
| Hinweise im Bericht | News-Seite sperrt dauerhaft (401/403): Hinweis, wo man sie ausschaltet. HTTP 429: das Widget bremst selbst |

## Bewertung einer Antwort
OK: 2xx mit lesbarem Inhalt, 304 (Feed unverändert), 404 (Symbol unbekannt, kein Fehler der Quelle). Fehler: keine Antwort, Zeitüberschreitung, 401/403, 429, 5xx, 2xx mit unlesbarem Inhalt.

## Technik
Der Hintergrund-Abruf meldet je Adresse schon Code und Fehler (`$Box.Meta`, seit 7.7); neu ist nur ein Merker, ob der Inhalt lesbar war. Gezählt wird auf dem UI-Thread in `Complete-FetchJob` und `Invoke-ParallelFetch`. Rechenkern: `Get-SourceName`, `Get-SourceOutcome`, `Add-SourceResult`, `Get-SourceState`, `Get-SourceRows`, `Format-SourceReport` in `core\03-Data.ps1`, mit Pester-Tests. Adressen werden nicht gespeichert (API-Schlüssel stehen in manchen Adressen).

## Nicht getestet
Syntaxprüfung, Pester und CI; nicht von Hand auf Windows.
